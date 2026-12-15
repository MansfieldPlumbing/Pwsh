param([Parameter(Mandatory)][hashtable] $Bindings)

# The Android binding creates the delegates and obtains nativeLibraryDir on the
# activity thread. All process I/O happens on the console worker.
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

        $argv = New-NativeStringVector (@($Path) + $Arguments) $strings
        # Managed environment changes on Android are absent from libc environ.
        # Pass the same process environment PowerShell sees to the native child.
        $variables = @([Environment]::GetEnvironmentVariables().GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" })
        $envp = New-NativeStringVector $variables $strings
        $result = $native.Spawn.Invoke($scratch, $strings[0], $actions, $attr, $argv, $envp)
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
    $child = @{ Id = 0; Fds = [int[]]@(-1, -1, -1) }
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
        foreach ($fd in $child.Fds) { if ($fd -ge 0) { [void]$native.Close.Invoke($fd) } }
        if ($memory -ne [IntPtr]::Zero) { $m::FreeHGlobal($memory) }
    }
}

Export-ModuleMember -Function Invoke-PwshNative
