param([Parameter(Mandatory)][hashtable] $Bindings)

# The Android binding creates the delegates and obtains nativeLibraryDir on the
# activity thread. Redirected I/O runs on the worker. PTY ticks are nonblocking.
$script:Native = $Bindings
$script:Marshal = [Runtime.InteropServices.Marshal]

function Assert-SpawnResult([int] $ErrorNumber, [string] $Operation) {
    if ($ErrorNumber -ne 0) { throw "$Operation failed (errno $ErrorNumber)." }
}

function New-NativeStringVector([string[]] $Values, [Collections.Generic.List[IntPtr]] $Strings) {
    $m = $script:Marshal
    $word = [IntPtr]::Size
    $vector = $m::AllocHGlobal(($Values.Count + 1) * $word)
    try {
        for ($i = 0; $i -lt $Values.Count; $i++) {
            if ($Values[$i].Contains([char]0)) { throw 'Native arguments and environment values cannot contain a NUL character.' }
            $address = $m::StringToCoTaskMemUTF8($Values[$i])
            $Strings.Add($address)
            $m::WriteIntPtr($vector, $i * $word, $address)
        }
        $m::WriteIntPtr($vector, $Values.Count * $word, [IntPtr]::Zero)
        $vector
    }
    catch { $m::FreeHGlobal($vector); throw }
}

# The static Linux Codex client does not find Android's system CA directory.
# Supply PEM roots only to that child. Leave explicit trust settings alone.
function New-CodexTrustBundle($Child) {
    $roots = '/apex/com.android.conscrypt/cacerts'
    if (![IO.Directory]::Exists($roots)) { $roots = '/system/etc/security/cacerts' }
    if (![IO.Directory]::Exists($roots)) { return }
    $bundle = [Text.StringBuilder]::new()
    foreach ($path in [IO.Directory]::EnumerateFiles($roots,'*.0')) {
        $pem = [regex]::Match([IO.File]::ReadAllText($path),'(?s)-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----')
        if ($pem.Success) { [void]$bundle.AppendLine($pem.Value) }
    }
    if (!$bundle.Length) { throw 'Android certificate store unavailable.' }
    $Child.Bundle = [IO.Path]::Combine($env:TMPDIR,"codex-$([guid]::NewGuid()).pem")
    [IO.File]::WriteAllText($Child.Bundle,$bundle.ToString())
}

function Start-InstalledProcess($Child, [string] $Path, [string[]] $Arguments) {
    $native = $script:Native
    $m = $script:Marshal
    $word = [IntPtr]::Size
    $memory = [IntPtr]::Zero
    $argv = [IntPtr]::Zero
    $envp = [IntPtr]::Zero
    $strings = [Collections.Generic.List[IntPtr]]::new()
    $parents = $Child.Fds
    $children = [int[]]@(-1, -1, -1)
    $actionsReady = $attrReady = $false
    try {
        $memory = $m::AllocHGlobal(2 * $word + 8)
        $actions = $memory
        $attr = [IntPtr]::Add($memory, $word)
        $scratch = [IntPtr]::Add($attr, $word)
        Assert-SpawnResult ($native.ActionsInit.Invoke($actions)) 'posix_spawn_file_actions_init'
        $actionsReady = $true
        Assert-SpawnResult ($native.AttrInit.Invoke($attr)) 'posix_spawnattr_init'
        $attrReady = $true
        if ($Child.Pty) {
            # Opening the slave after setsid gives the child its controlling
            # terminal. Keep the path alive until spawn consumes the actions.
            $parents[0] = $native.OpenPt.Invoke(0x80902) # O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC
            if ($parents[0] -lt 0) { throw "posix_openpt failed (errno $($m::GetLastPInvokeError()))." }
            if ($native.GrantPt.Invoke($parents[0]) -lt 0) { throw "grantpt failed (errno $($m::GetLastPInvokeError()))." }
            if ($native.UnlockPt.Invoke($parents[0]) -lt 0) { throw "unlockpt failed (errno $($m::GetLastPInvokeError()))." }
            $slave = $m::AllocCoTaskMem(128)
            $strings.Add($slave)
            Assert-SpawnResult ($native.PtsName.Invoke($parents[0], $slave, [IntPtr]128)) 'ptsname_r'
            Resize-PwshPty $Child $Child.Columns $Child.Rows
            Assert-SpawnResult ($native.SetFlags.Invoke($attr, 128)) 'POSIX_SPAWN_SETSID'
            Assert-SpawnResult ($native.AddOpen.Invoke($actions, 0, $slave, 2, 0)) 'posix_spawn_file_actions_addopen'
            foreach ($fd in 1, 2) {
                Assert-SpawnResult ($native.AddDup.Invoke($actions, 0, $fd)) 'posix_spawn_file_actions_adddup2'
            }
        }
        else {
            Assert-SpawnResult ($native.SetGroup.Invoke($attr, 0)) 'posix_spawnattr_setpgroup'
            Assert-SpawnResult ($native.SetFlags.Invoke($attr, 2)) 'posix_spawnattr_setflags' # POSIX_SPAWN_SETPGROUP

            for ($i = 0; $i -lt 3; $i++) {
                if ($native.SocketPair.Invoke(1, 0x80001, 0, $scratch) -lt 0) { # AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC
                    $errno = $m::GetLastPInvokeError()
                    throw "socketpair failed (errno $errno)."
                }
                $parents[$i] = $m::ReadInt32($scratch)
                $children[$i] = $m::ReadInt32($scratch, 4)
                if ($children[$i] -lt 3) {
                    # Keep each dup2 source away from the child's standard descriptors.
                    $moved = $native.Dup.Invoke($children[$i], 1030, 3) # F_DUPFD_CLOEXEC
                    if ($moved -lt 0) {
                        $errno = $m::GetLastPInvokeError()
                        throw "fcntl failed (errno $errno)."
                    }
                    [void]$native.Close.Invoke($children[$i])
                    $children[$i] = $moved
                }
                Assert-SpawnResult ($native.AddDup.Invoke($actions, $children[$i], $i)) 'posix_spawn_file_actions_adddup2'
            }
        }

        $argv = New-NativeStringVector (@($Path) + $Arguments) $strings
        # Managed environment changes on Android are absent from libc environ.
        # Pass the same process environment PowerShell sees to the native child.
        $variables = @([Environment]::GetEnvironmentVariables().GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" })
        if ($Child.Pty) { $variables = @($variables -cnotmatch '^TERM=') + 'TERM=xterm-256color' }
        if ([IO.Path]::GetFileName($Path) -ceq 'libpwsh-tool-codex.so' -and
            !$env:CODEX_CA_CERTIFICATE -and !$env:SSL_CERT_FILE) {
            New-CodexTrustBundle $Child
            if ($Child.Bundle) { $variables += "CODEX_CA_CERTIFICATE=$($Child.Bundle)" }
        }
        $envp = New-NativeStringVector $variables $strings
        $result = $native.Spawn.Invoke($scratch, $m::ReadIntPtr($argv), $actions, $attr, $argv, $envp)
        if ($result -eq 0) { $Child.Id = $m::ReadInt32($scratch) }
        else { Assert-SpawnResult $result 'posix_spawn' }
    }
    finally {
        foreach ($fd in $children) { if ($fd -ge 0) { [void]$native.Close.Invoke($fd) } }
        foreach ($address in $strings) { $m::FreeCoTaskMem($address) }
        if ($envp -ne [IntPtr]::Zero) { $m::FreeHGlobal($envp) }
        if ($argv -ne [IntPtr]::Zero) { $m::FreeHGlobal($argv) }
        if ($attrReady) { [void]$native.AttrDestroy.Invoke($attr) }
        if ($actionsReady) { [void]$native.ActionsDestroy.Invoke($actions) }
        if ($memory -ne [IntPtr]::Zero) { $m::FreeHGlobal($memory) }
    }
}

function Publish-NativeLine($Reader, $Cmdlet) {
    $line = $Reader.Line.ToString().TrimEnd("`r")
    [void]$Reader.Line.Clear()
    switch ($Reader.Stream) {
        'Error' {
            $Cmdlet.WriteError([Management.Automation.ErrorRecord]::new(
                [Exception]::new($line), 'NativeStderr', 'NotSpecified', $null))
        }
        'Information' { $Cmdlet.WriteInformation($line, [string[]]@('PwshNativeStderr')) }
        'Output' { $Cmdlet.WriteObject($line) }
    }
}

function Write-NativeText($Reader, [byte[]] $Bytes, [int] $Length, [bool] $End, $Cmdlet) {
    $charCount = $Reader.Decoder.GetChars($Bytes, 0, $Length, $Reader.Chars, 0, $End)
    $offset = 0
    while ($offset -lt $charCount) {
        $newline = [Array]::IndexOf[char]($Reader.Chars, [char]10, $offset, $charCount - $offset)
        $count = if ($newline -lt 0) { $charCount - $offset } else { $newline - $offset }
        if ($Reader.Line.Length + $count -gt 8MB) {
            throw [IO.InvalidDataException]::new('A native output line exceeded 8,388,608 characters.')
        }
        [void]$Reader.Line.Append($Reader.Chars, $offset, $count)
        if ($newline -lt 0) { break }
        Publish-NativeLine $Reader $Cmdlet
        $offset = $newline + 1
    }
    if ($End -and $Reader.Line.Length) { Publish-NativeLine $Reader $Cmdlet }
}

function Invoke-PwshNative {
    <# Runs a packaged executable by logical name and streams UTF-8 output.
       InputText is sent verbatim and followed by EOF. LASTEXITCODE holds
       the child's exit status, or 128 plus its terminating signal. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateScript({ $_ -cmatch '\A[a-z0-9][a-z0-9-]{0,47}\z' })][string] $Name,
        [string[]] $ArgumentList = @(),
        [AllowEmptyString()][string] $InputText = '',
        [ValidateSet('Error', 'Information')][string] $Stderr = 'Error'
    )
    $native = $script:Native
    $m = $script:Marshal
    $path = [IO.Path]::Combine($native.Directory, "libpwsh-tool-$Name.so")
    if (-not [IO.File]::Exists($path)) { throw "No installer-packaged executable named '$Name'." }

    $memory = [IntPtr]::Zero
    $child = @{ Pty = $false; Id = 0; Fds = [int[]]@(-1, -1, -1) }
    $reaped = $false
    $inputBytes = [Text.Encoding]::UTF8.GetBytes($InputText)
    $inputOffset = 0
    $buffer = [byte[]]::new(4096)
    $readers = foreach ($stream in 'Output', $Stderr) {
        @{ Decoder = [Text.Encoding]::UTF8.GetDecoder(); Chars = [char[]]::new(4097)
           Line = [Text.StringBuilder]::new(); Stream = $stream }
    }
    try {
        $memory = $m::AllocHGlobal(4100)
        $status = [IntPtr]::Add($memory, 4096)
        Start-InstalledProcess $child $path $ArgumentList
        while (-not $reaped -or $child.Fds[1] -ge 0 -or $child.Fds[2] -ge 0) {
            $worked = $false
            if ($child.Fds[0] -ge 0) {
                if ($inputOffset -lt $inputBytes.Length -and -not $reaped) {
                    $count = [Math]::Min(4096, $inputBytes.Length - $inputOffset)
                    $m::Copy($inputBytes, $inputOffset, $memory, $count)
                    $sent = [long]$native.Send.Invoke($child.Fds[0], $memory, [IntPtr]$count, 0x4040) # MSG_DONTWAIT | MSG_NOSIGNAL
                    if ($sent -gt 0) { $inputOffset += $sent; $worked = $true }
                    elseif ($sent -lt 0) {
                        $errno = $m::GetLastPInvokeError()
                        if ($errno -in 32, 104) { $inputOffset = $inputBytes.Length } # child closed stdin
                        elseif ($errno -notin 4, 11) { throw "send failed (errno $errno)." }
                    }
                }
                if ($inputOffset -eq $inputBytes.Length -or $reaped) {
                    [void]$native.Close.Invoke($child.Fds[0])
                    $child.Fds[0] = -1
                }
            }
            foreach ($fd in 1, 2) {
                if ($child.Fds[$fd] -lt 0) { continue }
                $count = [int]$native.Receive.Invoke($child.Fds[$fd], $memory, [IntPtr]4096, 0x40) # MSG_DONTWAIT
                if ($count -gt 0) {
                    $m::Copy($memory, $buffer, 0, $count)
                    Write-NativeText $readers[$fd - 1] $buffer $count $false $PSCmdlet
                    $worked = $true
                    continue
                }
                if ($count -lt 0) {
                    $errno = $m::GetLastPInvokeError()
                    if ($errno -eq 4 -or ($errno -eq 11 -and -not $reaped)) { continue }
                    if ($errno -notin 11, 104) { throw "recv failed (errno $errno)." }
                }
                Write-NativeText $readers[$fd - 1] $buffer 0 $true $PSCmdlet
                [void]$native.Close.Invoke($child.Fds[$fd])
                $child.Fds[$fd] = -1
            }
            if (-not $reaped) {
                $waited = $native.Wait.Invoke($child.Id, $status, 1) # WNOHANG
                if ($waited -gt 0) {
                    $reaped = $true
                    $statusWord = $m::ReadInt32($status)
                    $signal = $statusWord -band 0x7f
                    $global:LASTEXITCODE = if ($signal) { 128 + $signal } else { ($statusWord -shr 8) -band 0xff }
                }
                elseif ($waited -lt 0) {
                    $errno = $m::GetLastPInvokeError()
                    if ($errno -eq 10) { $reaped = $true } # ECHILD: never signal a PID we no longer own
                    if ($errno -ne 4) { throw "waitpid failed (errno $errno)." }
                }
            }
            if (-not $worked -and -not $reaped) { [Threading.Thread]::Sleep(15) }
        }
    }
    finally {
        if ($child.Id -gt 0 -and -not $reaped) {
            # Cancellation reaches this finally block via PowerShell's stop.
            [void]$native.Kill.Invoke(-$child.Id, 9)
            do { $waited = $native.Wait.Invoke($child.Id, $status, 0) }
            while ($waited -lt 0 -and $m::GetLastPInvokeError() -eq 4)
            $global:LASTEXITCODE = 128 + 9
        }
        if ($child.Bundle) { [IO.File]::Delete($child.Bundle) }
        foreach ($fd in $child.Fds) { if ($fd -ge 0) { [void]$native.Close.Invoke($fd) } }
        if ($memory -ne [IntPtr]::Zero) { $m::FreeHGlobal($memory) }
    }
}

# Resolve the additional libc exports only when opening the first terminal.
# A missing PTY entry point must not disable the redirected worker.
function Initialize-PtyBindings {
    if ($script:Native.ContainsKey('OpenPt')) { return }
    $p = [IntPtr]
    $script:Native = $script:Native + @{
        OpenPt = Get-NativeExport libc.so posix_openpt ([int]) @([int]) -CaptureError
        GrantPt = Get-NativeExport libc.so grantpt ([int]) @([int]) -CaptureError
        UnlockPt = Get-NativeExport libc.so unlockpt ([int]) @([int]) -CaptureError
        PtsName = Get-NativeExport libc.so ptsname_r ([int]) @([int], $p, $p)
        Ioctl = Get-NativeExport libc.so ioctl ([int]) @([int], $p, $p) -CaptureError
        AddOpen = Get-NativeExport libc.so posix_spawn_file_actions_addopen ([int]) @($p, [int], $p, [int], [uint32])
        Read = Get-NativeExport libc.so read $p @([int], $p, $p) -CaptureError
        Write = Get-NativeExport libc.so write $p @([int], $p, $p) -CaptureError
    }
}

function Start-PwshPty {
    param(
        [Parameter(Mandatory)][ValidateScript({ $_ -cmatch '\A[a-z0-9][a-z0-9-]{0,47}\z' })][string] $Name,
        [string[]] $ArgumentList = @(),
        [ValidateRange(1,32767)][int] $Columns = 80,
        [ValidateRange(1,32767)][int] $Rows = 24
    )
    $path = [IO.Path]::Combine($script:Native.Directory, "libpwsh-tool-$Name.so")
    if (-not [IO.File]::Exists($path)) { throw "No installer-packaged executable named '$Name'." }
    Initialize-PtyBindings
    $pty = @{
        Pty = $true; Id = 0; Fds = [int[]]@(-1); Columns = $Columns; Rows = $Rows
        Exited = $false; ExitCode = $null; Reaped = $false; Memory = [IntPtr]::Zero
        Bytes = [byte[]]::new(4096); Chars = [char[]]::new(4097); Decoder = [Text.Encoding]::UTF8.GetDecoder()
        Pending = [IO.MemoryStream]::new(); Offset = 0
    }
    try {
        $pty.Memory = $script:Marshal::AllocHGlobal(4096)
        Start-InstalledProcess $pty $path $ArgumentList
        return $pty
    }
    catch { Stop-PwshPty $pty; throw }
}

function Resize-PwshPty($Pty, [ValidateRange(1,32767)][int] $Columns, [ValidateRange(1,32767)][int] $Rows) {
    if ($Pty.Exited -or $Pty.Reaped) { return }
    $m = $script:Marshal
    $m::WriteInt16($Pty.Memory, 0, $Rows)
    $m::WriteInt16($Pty.Memory, 2, $Columns)
    $m::WriteInt32($Pty.Memory, 4, 0)
    if ($script:Native.Ioctl.Invoke($Pty.Fds[0], [IntPtr]0x5414, $Pty.Memory) -lt 0) {
        throw "TIOCSWINSZ failed (errno $($m::GetLastPInvokeError()))."
    }
    $Pty.Columns = $Columns
    $Pty.Rows = $Rows
}

function Send-PwshPty($Pty, [string] $Text) {
    if ($Pty.Exited -or $Pty.Reaped -or !$Text.Length) { return }
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
    if ($Pty.Pending.Length + $bytes.Length -gt 1MB) { throw 'PTY input queue exceeded 1 MiB.' }
    $Pty.Pending.Write($bytes, 0, $bytes.Length)
}

function Receive-PwshPty($Pty) {
    # One bounded turn per tab. Keep byte offsets across short writes and
    # decoder state across reads, even for escape sequences with no newline.
    if ($Pty.Exited) { return '' }
    $m = $script:Marshal
    $native = $script:Native
    $fd = $Pty.Fds[0]
    $memory = $Pty.Memory
    $remaining = [int]$Pty.Pending.Length - $Pty.Offset
    if ($remaining -gt 0 -and !$Pty.Reaped) {
        $length = [Math]::Min(4096, $remaining)
        $m::Copy($Pty.Pending.GetBuffer(), $Pty.Offset, $memory, $length)
        $sent = [int]$native.Write.Invoke($fd, $memory, [IntPtr]$length)
        if ($sent -lt 0) {
            $errno = $m::GetLastPInvokeError()
            if ($errno -notin 4, 5, 11) { throw "PTY write failed (errno $errno)." }
        }
        elseif ($sent -eq $remaining) { $Pty.Pending.SetLength(0); $Pty.Offset = 0 }
        else { $Pty.Offset += $sent }
    }
    if (!$Pty.Reaped) {
        $waited = $native.Wait.Invoke($Pty.Id, $memory, 1)
        if ($waited -gt 0) {
            $Pty.Reaped = $true
            $status = $m::ReadInt32($memory)
            $signal = $status -band 0x7f
            $Pty.ExitCode = if ($signal) { 128 + $signal } else { ($status -shr 8) -band 255 }
        }
        elseif ($waited -lt 0) {
            $errno = $m::GetLastPInvokeError()
            if ($errno -eq 10) { $Pty.Reaped = $true }
            elseif ($errno -ne 4) { throw "PTY waitpid failed (errno $errno)." }
        }
    }
    $count = [int]$native.Read.Invoke($fd, $memory, [IntPtr]4096)
    if ($count -lt 0) {
        $errno = $m::GetLastPInvokeError()
        if ($errno -eq 4) { return '' }
        # Linux masters report EIO when the last slave closes.
        if ($errno -notin 5, 11) { throw "PTY read failed (errno $errno)." }
        $count = 0
    }
    $done = $Pty.Reaped -and !$count
    if ($count) { $m::Copy($memory, $Pty.Bytes, 0, $count) }
    $n = $Pty.Decoder.GetChars($Pty.Bytes, 0, $count, $Pty.Chars, 0, $done)
    if ($done) { Stop-PwshPty $Pty }
    return [string]::new($Pty.Chars, 0, $n)
}

function Stop-PwshPty($Pty) {
    if (!$Pty -or $Pty.Exited) { return }
    $native = $script:Native
    $m = $script:Marshal
    try {
        if ($Pty.Id -gt 0 -and !$Pty.Reaped) {
            [void]$native.Kill.Invoke(-$Pty.Id, 9)
            do { $waited = $native.Wait.Invoke($Pty.Id, $Pty.Memory, 0) }
            while ($waited -lt 0 -and $m::GetLastPInvokeError() -eq 4)
            $Pty.ExitCode = 137
        }
    }
    finally {
        $Pty.Exited = $true
        if ($Pty.Fds[0] -ge 0) { [void]$native.Close.Invoke($Pty.Fds[0]); $Pty.Fds[0] = -1 }
        if ($Pty.Memory -ne [IntPtr]::Zero) { $m::FreeHGlobal($Pty.Memory); $Pty.Memory = [IntPtr]::Zero }
        $Pty.Pending.Dispose()
        if ($Pty.Bundle) { [IO.File]::Delete($Pty.Bundle) }
    }
}

Export-ModuleMember -Function Invoke-PwshNative, Start-PwshPty, Send-PwshPty, Receive-PwshPty, Resize-PwshPty, Stop-PwshPty
