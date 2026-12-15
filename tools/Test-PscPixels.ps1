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
. "$PSScriptRoot/Test-CubeVisibility.ps1"
$overlaps = Test-CubeVisibility $app $session.Pixels
$session.Pixels[0] = 1
try {
    $null = Test-CubeVisibility $app $session.Pixels
    throw 'Missing visibility failure'
}
catch { if ($_.Exception.Message -notlike 'Occlusion mismatch*') { throw } }
Complete-Turn
# Drag the far row of the top face through partial turns in both directions.
$session.Pointer.Invoke(0,9,260,90,0)
foreach ($shift in 20,50,78,115,-42,-85) {
    $session.Pointer.Invoke(2,9,(260+$shift),90,0)
    Complete-Turn
    if (!$app.Held) { throw 'Missed rear slice' }
    $overlaps += Test-CubeVisibility $app $session.Pixels
}
$session.Pointer.Invoke(3,-1,0,0,0)
Complete-Turn
if ((Get-FrameHash) -ne $initial) { throw 'Rear slice cancel' }
"PASS sampled visibility across $overlaps overlapping fragments, including rear turns and corruption control"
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
$held = Get-FrameHash
Complete-Turn
if (!$app.Held -or $held -eq $initial -or (Get-FrameHash) -ne $held) { throw 'Slice advanced while held' }
$session.Pointer.Invoke(2,7,276,260,4)
$session.Pointer.Invoke(1,7,276,260,5)
Complete-Turn
if ((Get-FrameHash) -ne $initial) { throw 'Returning before release should undo the preview' }
$session.Pointer.Invoke(0,7,260,260,6)
$session.Pointer.Invoke(2,7,360,260,7)
$session.Pointer.Invoke(3,-1,0,0,8)
Complete-Turn
if ((Get-FrameHash) -ne $initial) { throw 'Cancel committed a turn' }
$session.Pointer.Invoke(0,7,260,260,9)
$session.Pointer.Invoke(2,7,360,260,10)
$session.Pointer.Invoke(1,7,360,260,11)
Complete-Turn
$turned = Get-FrameHash
if ($turned -eq $initial -or $turned -eq $held) { throw 'Slice drag did not alter pixels' }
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
$deckType = $ws.GetType('ControlDeck',$true)
$deck = [Activator]::CreateInstance($deckType)
$file = Join-Path ([IO.Path]::GetTempPath()) ('pixel-' + [Guid]::NewGuid().ToString('N') + '.controls')
try {
    $deck.Open($file,5)
    $deck.Width = 1000; $deck.Height = 1500; $deck.Unit = 140
    $deck.Editing = $true
    $other = $deck.X(2)
    $original = $deck.X(1)
    $deck.Edit(1,0,20,20); $deck.Edit(1,2,310,-500); $deck.Edit(1,1,310,-500)
    if ($deck.X(1) -le $original -or $deck.Y(1) -ge 1000 -or $deck.X(2) -ne $other) { throw 'Move isolation' }
    $deck.Edit(1,0,100,100); $deck.Edit(1,1,100,100)
    if ($deck.Scale(1) -le 1.0 -or $deck.Scale(2) -ne 1.0 -or !$deck.Save()) { throw 'Size isolation' }
    $reload = [Activator]::CreateInstance($deckType)
    $reload.Open($file,5)
    if (($reload.Data -join ',') -ne ($deck.Data -join ',')) { throw 'Layout persistence' }
    $reload.Reset()
    if ($reload.Scale(1) -ne 1.0) { throw 'Reset layout' }
    [IO.File]::WriteAllBytes($file,[byte[]]@(1,2))
    $reload.Open($file,5)
    if ($reload.Data.Length -ne 24) { throw 'Bad length' }
    'PASS controller placement, independent sizing, persistence, reset and malformed layout'
}
finally { [IO.File]::Delete($file) }
