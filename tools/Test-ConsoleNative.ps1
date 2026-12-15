# Drive the native command on a desktop through simulated bionic calls.
# The named executable is an empty marker. No child runs in this test.
$ErrorActionPreference = 'Stop'
$nativeModule = Join-Path $PSScriptRoot '../modules/ConsoleNative.psm1'
$directory = [IO.Directory]::CreateTempSubdirectory('pwsh-native-test-')
$marker = Join-Path $directory.FullName 'libpwsh-tool-stdio.so'
$marshal = [Runtime.InteropServices.Marshal]

function New-NativeTestBindings($State, [IntPtr] $ErrorAddress) {
    $marshal = [Runtime.InteropServices.Marshal]
    @{
        Directory = $directory.FullName
        Errno = [Func[IntPtr]]{ $ErrorAddress }.GetNewClosure()
        SocketPair = [Func[int, int, int, IntPtr, int]]{
            param($domain, $type, $protocol, $addresses)
            if ($domain -ne 1 -or $type -ne 0x80001 -or $protocol -ne 0) { throw 'Expected close-on-exec Unix sockets.' }
            $marshal::WriteInt32($addresses, $State.NextFd++)
            $marshal::WriteInt32($addresses, 4, $State.NextFd++)
            0
        }.GetNewClosure()
        Close = [Func[int, int]]{
            param($fd)
            if (-not $State.Closed.Add($fd)) { throw "Descriptor $fd was closed twice." }
            0
        }.GetNewClosure()
        ActionsInit = [Func[IntPtr, int]]{ 0 }
        ActionsDestroy = [Func[IntPtr, int]]{ $State.ActionsDestroyed++; 0 }.GetNewClosure()
        AttrInit = [Func[IntPtr, int]]{ 0 }
        AttrDestroy = [Func[IntPtr, int]]{ $State.AttributesDestroyed++; 0 }.GetNewClosure()
        AddDup = [Func[IntPtr, int, int, int]]{
            param($actions, $source, $target)
            $State.Duplicated.Add($target, $source)
            0
        }.GetNewClosure()
        SetGroup = [Func[IntPtr, int, int]]{
            param($attributes, $group)
            if ($group -ne 0) { throw 'The child must start its own process group.' }
            0
        }
        SetFlags = [Func[IntPtr, int16, int]]{
            param($attributes, $flags)
            if ($flags -ne 2) { throw 'Expected POSIX_SPAWN_SETPGROUP.' }
            0
        }
        Spawn = [Func[IntPtr, IntPtr, IntPtr, IntPtr, IntPtr, IntPtr, int]]{
            param($child, $path, $actions, $attributes, $argv, $environment)
            $State.Path = $marshal::PtrToStringUTF8($path)
            for ($offset = 0; $offset -lt 4 * [IntPtr]::Size; $offset += [IntPtr]::Size) {
                $arg = $marshal::ReadIntPtr($argv, $offset)
                if ($arg -eq [IntPtr]::Zero) { break }
                $State.Arguments.Add($marshal::PtrToStringUTF8($arg))
            }
            for ($offset = 0; ; $offset += [IntPtr]::Size) {
                $value = $marshal::ReadIntPtr($environment, $offset)
                if ($value -eq [IntPtr]::Zero) { break }
                if ($marshal::PtrToStringUTF8($value) -ceq 'PWSH_NATIVE_TEST_ENV=from worker') {
                    $State.ManagedEnvironmentPassed = $true
                }
            }
            if ($State.SpawnError) { return $State.SpawnError }
            $marshal::WriteInt32($child, 123)
            0
        }.GetNewClosure()
        Send = [Func[int, IntPtr, IntPtr, int, IntPtr]]{
            param($fd, $buffer, $count, $flags)
            if ($fd -ne 10 -or $flags -ne 0x4040) { throw 'Expected a nonblocking write to stdin without SIGPIPE.' }
            if ($State.SendRetries -gt 0) {
                $State.SendRetries--
                $marshal::WriteInt32($ErrorAddress, 11)
                return [IntPtr](-1)
            }
            $n = [Math]::Min(2, [int]$count)
            $bytes = [byte[]]::new($n)
            $marshal::Copy($buffer, $bytes, 0, $n)
            $State.Input.AddRange($bytes)
            [IntPtr]$n
        }.GetNewClosure()
        Receive = [Func[int, IntPtr, IntPtr, int, IntPtr]]{
            param($fd, $buffer, $count, $flags)
            if ($fd -notin 12, 14 -or $flags -ne 0x40) { throw 'Expected nonblocking reads from stdout and stderr.' }
            $queue = $State.Streams[$fd]
            if (-not $queue.Count) { return [IntPtr]::Zero }
            $bytes = $queue.Dequeue()
            $marshal::Copy($bytes, 0, $buffer, $bytes.Length)
            [IntPtr]$bytes.Length
        }.GetNewClosure()
        Wait = [Func[int, IntPtr, int, int]]{
            param($child, $status, $flags)
            if ($child -ne 123) { throw "Tried to wait on unrelated PID $child." }
            $State.WaitFlags.Add($flags)
            if ($State.WaitError) {
                $marshal::WriteInt32($ErrorAddress, $State.WaitError)
                return -1
            }
            if ($flags -eq 1 -and -not $State.Closed.Contains(10)) { return 0 }
            $marshal::WriteInt32($status, 7 -shl 8)
            $child
        }.GetNewClosure()
        Kill = [Func[int, int, int]]{
            param($group, $signal)
            if ($group -ne -123 -or $signal -ne 9) { throw 'Tried to terminate an unrelated process group.' }
            $State.Killed = $true
            0
        }.GetNewClosure()
    }
}

function New-NativeTestState {
    @{
        NextFd = 10; SendRetries = 1; SpawnError = 0; WaitError = 0; Killed = $false
        ActionsDestroyed = 0; AttributesDestroyed = 0
        Input = [Collections.Generic.List[byte]]::new()
        Arguments = [Collections.Generic.List[string]]::new()
        Closed = [Collections.Generic.HashSet[int]]::new()
        Duplicated = [Collections.Generic.Dictionary[int,int]]::new()
        WaitFlags = [Collections.Generic.List[int]]::new()
        Streams = @{
            12 = [Collections.Generic.Queue[byte[]]]::new()
            14 = [Collections.Generic.Queue[byte[]]]::new()
        }
    }
}

function Assert-ResourcesReleased($State) {
    if (-not $State.Closed.SetEquals([int[]](10..15)) -or $State.ActionsDestroyed -ne 1 -or $State.AttributesDestroyed -ne 1) {
        throw 'The launch did not release its sockets and spawn resources exactly once.'
    }
}

$errorAddress = [IntPtr]::Zero
$previousTestEnvironment = [Environment]::GetEnvironmentVariable('PWSH_NATIVE_TEST_ENV')
try {
    $errorAddress = $marshal::AllocHGlobal(4)
    [Environment]::SetEnvironmentVariable('PWSH_NATIVE_TEST_ENV', 'from worker')
    [IO.File]::WriteAllBytes($marker, [byte[]]::new(0))

    $state = New-NativeTestState
    $state.Streams[12].Enqueue([byte[]](0x61, 0xc3))
    $state.Streams[12].Enqueue([byte[]](0xa9, 13, 10, 0x62))
    $state.Streams[14].Enqueue([Text.Encoding]::UTF8.GetBytes("separate stderr`n"))
    Import-Module $nativeModule -ArgumentList (New-NativeTestBindings $state $errorAddress) -Force
    $output = @(Invoke-PwshNative stdio -ArgumentList 'two words', '' -InputText 'partial writes' -ErrorAction SilentlyContinue -ErrorVariable nativeErrors)
    if ($state.Path -cne $marker -or $state.Arguments.Count -ne 3 -or
        $state.Arguments[1] -cne 'two words' -or $state.Arguments[2] -cne '' -or -not $state.ManagedEnvironmentPassed -or
        $state.Duplicated[0] -ne 11 -or $state.Duplicated[1] -ne 13 -or $state.Duplicated[2] -ne 15 -or
        [Text.Encoding]::UTF8.GetString($state.Input.ToArray()) -cne 'partial writes' -or
        $output.Count -ne 2 -or $output[0] -cne ('a' + [char]0xe9) -or $output[1] -cne 'b' -or
        $nativeErrors.Count -ne 1 -or $nativeErrors[0].Exception.Message -cne 'separate stderr' -or
        $LASTEXITCODE -ne 7 -or $state.Killed -or $state.WaitFlags.Contains(0)) { throw 'Unexpected native process I/O or exit status.' }
    Assert-ResourcesReleased $state
    Write-Output 'PASS argv, managed environment, partial stdin, independent UTF-8 output and normal exit'

    $state = New-NativeTestState
    $event = '{"type":"item.completed","text":"' + ('x' * 70000) + '"}'
    $bytes = [Text.Encoding]::UTF8.GetBytes($event + "`n" + '{"type":"turn.completed"}' + "`n")
    for ($i = 0; $i -lt $bytes.Length; $i += 4096) {
        $count = [Math]::Min(4096, $bytes.Length - $i)
        $chunk = [byte[]]::new($count)
        [Array]::Copy($bytes, $i, $chunk, 0, $count)
        $state.Streams[12].Enqueue($chunk)
    }
    $state.Streams[14].Enqueue([Text.Encoding]::UTF8.GetBytes("progress on stderr`n"))
    Import-Module $nativeModule -ArgumentList (New-NativeTestBindings $state $errorAddress) -Force
    $output = @(Invoke-PwshNative stdio -InputText 'prompt' -Stderr Information -ErrorAction Stop -InformationVariable diagnostics)
    if ($output.Count -ne 2 -or $output[0] -cne $event -or $output[1] -cne '{"type":"turn.completed"}' -or
        $diagnostics.Count -ne 1 -or $diagnostics[0].MessageData -cne 'progress on stderr' -or
        $diagnostics[0].Tags -notcontains 'PwshNativeStderr' -or $LASTEXITCODE -ne 7 -or $state.Killed) {
        throw 'The JSON Lines or stderr information stream changed during redirected I/O.'
    }
    Assert-ResourcesReleased $state
    Write-Output 'PASS large JSON Lines stay intact and stderr progress stays separate'

    $state = New-NativeTestState
    $state.SpawnError = 13
    Import-Module $nativeModule -ArgumentList (New-NativeTestBindings $state $errorAddress) -Force
    try { Invoke-PwshNative stdio; throw 'Spawn failure was not reported.' }
    catch { if ($_.Exception.Message -ne 'posix_spawn failed (errno 13).') { throw } }
    if ($state.Killed -or $state.WaitFlags.Count) { throw 'Spawn failure attempted to control a nonexistent child.' }
    Assert-ResourcesReleased $state
    Write-Output 'PASS failed spawn releases resources without signalling or waiting'

    $state = New-NativeTestState
    $state.Streams[14].Enqueue([Text.Encoding]::UTF8.GetBytes("terminating stderr`n"))
    Import-Module $nativeModule -ArgumentList (New-NativeTestBindings $state $errorAddress) -Force
    try { Invoke-PwshNative stdio -ErrorAction Stop; throw 'The terminating stderr error was lost.' }
    catch { if ($_.Exception.Message -ne 'terminating stderr') { throw } }
    if (-not $state.Killed -or $state.WaitFlags.Count -ne 1 -or $state.WaitFlags[0] -ne 0 -or $LASTEXITCODE -ne 137) {
        throw 'Interrupted process did not get terminated and reaped.'
    }
    Assert-ResourcesReleased $state
    Write-Output 'PASS interrupted command terminates its process group and reaps the child'

    $state = New-NativeTestState
    $state.WaitError = 10
    Import-Module $nativeModule -ArgumentList (New-NativeTestBindings $state $errorAddress) -Force
    try { Invoke-PwshNative stdio; throw 'Lost child was not reported.' }
    catch { if ($_.Exception.Message -ne 'waitpid failed (errno 10).') { throw } }
    if ($state.Killed -or $state.WaitFlags.Contains(0)) { throw 'Cleanup attempted to signal or reap a lost PID.' }
    Assert-ResourcesReleased $state
    Write-Output 'PASS ECHILD releases resources without signalling a potentially reused PID'
}
finally {
    Remove-Module ConsoleNative -ErrorAction SilentlyContinue
    [Environment]::SetEnvironmentVariable('PWSH_NATIVE_TEST_ENV', $previousTestEnvironment)
    if ($errorAddress -ne [IntPtr]::Zero) { $marshal::FreeHGlobal($errorAddress) }
    [IO.File]::Delete($marker)
    $directory.Delete()
}
