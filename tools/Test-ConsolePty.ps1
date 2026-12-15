# Simulated bionic calls. No Android device or actual child required.
$ErrorActionPreference = 'Stop'
$directory = [IO.Directory]::CreateTempSubdirectory('pwsh-pty-')
$marker = Join-Path $directory.FullName 'libpwsh-tool-test.so'
$m = [Runtime.InteropServices.Marshal]
$state = @{ Closed = 0; Killed = 0; Reads = 0; Writes = 0; Exit = $false; Error = 0 }
$bindings = @{
    Directory = $directory.FullName
    ActionsInit = [Func[IntPtr,int]]{ 0 }
    ActionsDestroy = [Func[IntPtr,int]]{ 0 }
    AttrInit = [Func[IntPtr,int]]{ 0 }
    AttrDestroy = [Func[IntPtr,int]]{ 0 }
    OpenPt = [Func[int,int]]{ param($flags)
        if ($flags -ne 0x80902) { throw 'Missing nonblocking, no-ctty or close-on-exec flag.' }
        15
    }
    GrantPt = [Func[int,int]]{ 0 }
    UnlockPt = [Func[int,int]]{ 0 }
    PtsName = [Func[int,IntPtr,IntPtr,int]]{ param($fd,$address,$length)
        $m::WriteInt32($address, 42)
        0
    }
    Ioctl = [Func[int,IntPtr,IntPtr,int]]{ param($fd,$request,$address)
        if ($fd -ne 15 -or [int]$request -ne 0x5414) { throw 'Unexpected ioctl.' }
        $state.Size = "$($m::ReadInt16($address,2))x$($m::ReadInt16($address,0))"
        0
    }
    SetFlags = [Func[IntPtr,int16,int]]{ param($attr,$flags)
        if ($flags -ne 128) { throw 'Expected setsid.' }
        0
    }
    AddOpen = [Func[IntPtr,int,IntPtr,int,uint32,int]]{ param($actions,$fd,$address,$flags,$mode)
        if ($fd -or $flags -ne 2 -or $m::ReadInt32($address) -ne 42) { throw 'Expected slave on stdin.' }
        0
    }
    AddDup = [Func[IntPtr,int,int,int]]{ param($actions,$source,$target)
        if ($source -or $target -notin 1,2) { throw 'Expected shared PTY slave.' }
        0
    }
    Spawn = [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr,IntPtr,int]]{ param($child,$path,$actions,$attrs,$argv,$envp)
        if ($m::PtrToStringUTF8($path) -cne $marker) { throw 'Spawned wrong executable.' }
        if ($state.Size -ne '80x24') { throw 'Missing initial PTY size.' }
        $m::WriteInt32($child, 123)
        $state.Error
    }
    Wait = [Func[int,IntPtr,int,int]]{ param($child,$status,$flags)
        if ($child -ne 123) { throw 'Unrelated child.' }
        if ($state.NoChild) { $m::SetLastPInvokeError(10); return -1 }
        if ($flags -and !$state.Exit) { return 0 }
        $m::WriteInt32($status, 7 -shl 8)
        123
    }
    Write = [Func[int,IntPtr,IntPtr,IntPtr]]{ param($fd,$address,$length)
        if (!$state.Writes++) { $m::SetLastPInvokeError(11); return [IntPtr](-1) }
        $state.Input += [char]$m::ReadByte($address)
        [IntPtr]1
    }
    Read = [Func[int,IntPtr,IntPtr,IntPtr]]{ param($fd,$address,$length)
        if (!$state.Reads++) { $m::SetLastPInvokeError(11); return [IntPtr](-1) }
        if ($state.Reads -gt 4) { $m::SetLastPInvokeError(5); return [IntPtr](-1) }
        $m::WriteByte($address, [Text.Encoding]::UTF8.GetBytes('€')[$state.Reads-2])
        [IntPtr]1
    }
    Kill = [Func[int,int,int]]{ param($group,$signal)
        if ($group -ne -123 -or $signal -ne 9) { throw 'Expected group cancellation.' }
        $state.Killed++
        0
    }
    Close = [Func[int,int]]{ param($fd)
        if ($fd -ne 15) { throw 'Closed wrong descriptor.' }
        $state.Closed++
        0
    }
}
try {
    [IO.File]::WriteAllBytes($marker, @())
    Import-Module (Join-Path $PSScriptRoot '../modules/ConsoleNative.psm1') -ArgumentList $bindings -Force
    $state.Input = ''
    $pty = Start-PwshPty test
    Resize-PwshPty $pty 100 32
    if ($state.Size -ne '100x32') { throw 'Resize failed.' }
    Send-PwshPty $pty "`e[B"
    $text = ''
    foreach ($tick in 1..5) {
        if ($tick -eq 4) { $state.Exit = $true }
        $text += Receive-PwshPty $pty
    }
    Stop-PwshPty $pty
    if ($state.Input -cne "`e[B" -or $text -cne '€') { throw 'Lost bytes during partial I/O.' }
    if (!$pty.Exited -or $pty.ExitCode -ne 7 -or $state.Closed -ne 1 -or $state.Killed) { throw 'Unexpected PTY exit.' }
    $pty = Start-PwshPty test
    Stop-PwshPty $pty
    Stop-PwshPty $pty
    if ($state.Killed -ne 1 -or $state.Closed -ne 2 -or $pty.ExitCode -ne 137) { throw 'Expected idempotent cancellation.' }
    $state.NoChild = $true
    $pty = Start-PwshPty test
    $null = Receive-PwshPty $pty
    if (!$pty.Exited -or $state.Killed -ne 1 -or $state.Closed -ne 3) { throw 'ECHILD led to unsafe cleanup.' }
    $state.Error = 13
    try { Start-PwshPty test; throw 'Expected spawn failure.' }
    catch { if ($_.Exception.Message -notmatch 'errno 13') { throw } }
    if ($state.Killed -ne 1 -or $state.Closed -ne 4) { throw 'Failed spawn leaked a master or killed an unrelated group.' }
    $state.Error = 0
    Import-Module (Join-Path $PSScriptRoot '../modules/ConsoleSession.psm1')
    $tabs = New-ConsoleTabs
    $tabs.OpenSettings()
    Add-TerminalTab $tabs test
    $tab = $tabs.Active
    if (!$tab.Busy() -or !$tab.Model.Terminal -or (Receive-ConsoleTabs $tabs) -or $tab.Session) { throw 'Terminal acquired a worker.' }
    $tab.Close()
    if ($tab.Busy() -or $state.Killed -ne 2 -or $state.Closed -ne 5) { throw 'Tab failed to stop its child.' }
    'PASS PTY spawn, resize, partial input, split UTF-8, post-exit drain, cancellation and failed spawn'
}
finally {
    if ($pty) { Stop-PwshPty $pty }
    Remove-Module ConsoleNative -ErrorAction SilentlyContinue
    $directory.Delete($true)
}
