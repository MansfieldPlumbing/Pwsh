#requires -Version 7.7
param([Parameter(Mandatory)][string] $WorkspacePath,[Parameter(Mandatory)][string] $AppPath)
$ErrorActionPreference = 'Stop'
$ws = [Reflection.Assembly]::LoadFrom($WorkspacePath)
$assembly = [Reflection.Assembly]::LoadFrom($AppPath)
if ($assembly.GetReferencedAssemblies().Name -cne 'System.Private.CoreLib') { throw 'Unexpected app dependency' }
$appType = $assembly.GetType('PixelApp',$true)
$app = [Activator]::CreateInstance($appType)
$session = [Activator]::CreateInstance($ws.GetType('PixelSession',$true))
foreach ($name in 'Frame','Input','Pointer','Key','Labels') {
    $field = $session.GetType().GetField($name)
    $field.SetValue($session,$appType.GetMethod($name).CreateDelegate($field.FieldType,$app))
}
function Get-FrameHash {
    $bytes = [byte[]]::new($session.Pixels.Length*4)
    [Buffer]::BlockCopy($session.Pixels,0,$bytes,0,$bytes.Length)
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
}
function Complete-Turn {
    for ($n=0; $n -lt 12; $n++) {
        $script:clock += [long]([Diagnostics.Stopwatch]::Frequency/15)
        if (!$session.Draw($script:clock)) { return }
    }
    throw 'Non-terminating turn'
}
$clock = [Diagnostics.Stopwatch]::GetTimestamp()
$session.Attach(512,512)
if ($session.Draw($clock)) { throw 'Idle app asked to animate' }
$initial = Get-FrameHash
if ($app.Visible -lt 20) { throw 'Insufficient geometry' }
foreach ($command in 1,2,3) {
    for ($i=1; $i -le 4; $i++) {
        $session.Input.Invoke($command)
        Complete-Turn
        if (((Get-FrameHash) -eq $initial) -ne ($i -eq 4)) { throw "Quarter turn $command/$i" }
    }
}
$session.Pointer.Invoke(0,7,260,260,1)
$session.Pointer.Invoke(2,6,360,260,2)
if ($app.Move) { throw 'Wrong pointer moved slice' }
$session.Pointer.Invoke(2,7,360,260,3)
Complete-Turn
$turned = Get-FrameHash
if ($turned -eq $initial) { throw 'Slice drag did not alter pixels' }
$session.Detach()
if ($session.Draw($clock) -or $session.Pixels) { throw 'Detached surface drew' }
$session.Attach(512,512)
Complete-Turn
if ((Get-FrameHash) -ne $turned) { throw 'State lost on reattach' }
$session.Input.Invoke(5)
$session.Pointer.Invoke(0,1,5,5,4)
$session.Pointer.Invoke(3,-1,0,0,5)
$session.Pointer.Invoke(2,1,70,20,6)
Complete-Turn
if ((Get-FrameHash) -ne $initial) { throw 'Cancel failed' }
if ($session.Key.Invoke(4,0,0) -or !$session.Key.Invoke(62,0,0)) { throw 'Key routing' }
if (!$session.Draw($clock)) { throw 'Spin did not start' }
$session.Input.Invoke(5)
$session.Detach()
$session.Attach(320,200)
Complete-Turn
if ($session.Pixels.Length -ne 64000) { throw 'Resize failed' }
$session.Detach()
"PASS PSC pixel app, 12 quarter turns, pointer capture, cancel, key, detach, retained state and resize. Initial $initial"
