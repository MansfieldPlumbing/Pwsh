<#
.SYNOPSIS
Tests the private CanvasDemo app and optionally writes it to a new *.canvas.ps1 file.
.DESCRIPTION
Uses the packed cell producer from MansfieldPlumbing/Pwsh commit
cf8e50145ac35761e2ecd8fa565b5958963d03d2, scripts/CellCanvas.ps1.
The original Activity, SurfaceView, shader, benchmark and frame loop stay out.
Copy the resulting script to the private Apps directory for manual activation.
No APK, signing, installation or Android renderer qualification is performed.
#>
param([string]$OutputPath)
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot '../scripts/CellCanvas.ps1'
$bytes = [IO.File]::ReadAllBytes($source)
if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -cne
    '8E96992365A72E81B1A1EEB518AE9052020519EA175EC5465BAC4A989928F3B9') {
    throw 'Frozen CellCanvas source digest mismatch.'
}
$lines = [Text.Encoding]::UTF8.GetString($bytes).Split("`n")
function Convert-DonorSection([int]$first,[int]$last) {
    $text = $lines[($first-1)..($last-1)] -join "`n"
    $text = $text.Replace('function global:', 'function ').Replace('$script:', '$state.').Replace('$global:', '$state.')
    $text = $text -replace '\[CanvasMode\]::(\w+)', '''$1''' -replace '\[CanvasMode\]', '[string]'
    $text = $text -replace '\[Android.Graphics.Color\]::Rgb\((\d+), (\d+), (\d+)\).ToArgb\(\)', '(ConvertTo-ArgbColor $1 $2 $3)'
    $text.Replace('ANDROID GPU CANVAS','ANDROID CANVAS')
}
$appText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../scripts/probes/graphics/CanvasDemo.template.ps1'))
$appText = $appText.Replace('# @initialization', ((Convert-DonorSection 16 52) + "`n" + (Convert-DonorSection 206 224)))
$appText = $appText.Replace('# @controls', (Convert-DonorSection 53 72))
$appText = $appText.Replace('# @producer', (Convert-DonorSection 73 205))
$open = [scriptblock]::Create($appText)

# Exercise the actual emitted app with recording Canvas commands.
function ConvertTo-ArgbColor($r,$g,$b) { ($r -shl 16) -bor ($g -shl 8) -bor $b }
function Measure-CanvasText($Text,$Size) { $Size * 0.6 }
function Add-CanvasRect($Canvas,$Left,$Top,$Right,$Bottom,$Color) {
    if ($Left -lt 0 -or $Top -lt 0 -or $Right -gt $Canvas.Width+0.01 -or $Bottom -gt $Canvas.Height+0.01) {
        throw 'Rectangle escaped content.'
    }
    $Canvas.Colors.Add($Color)
}
function Add-CanvasText($Canvas,$Text,$X,$Y,$Size,$Color) { $Canvas.Text.Add($Text) }
$app = & $open
$other = & $open
$s = $app.State
$c = @{ Width=1080; Height=720; Colors=[Collections.Generic.List[int]]::new(); Text=[Collections.Generic.List[string]]::new() }
& $app.Draw $s $c $c.Width $c.Height
if ($s.Animating -or $c.Text -notcontains ' WAITING FOR INPUT... ') { throw 'Idle touch screen failed.' }
$down = @{ Type='motion'; Action=0; Pointers=1 }
if (!(& $app.Input $s $down 180 360) -or !$s.TouchAt.Count) { throw 'No touch registered.' }
$s.TouchAt[0] -= 501
& $app.Draw $s $c $c.Width $c.Height
if ($s.Animating -or $s.TouchAt.Count) { throw 'Expired touch still active.' }
if (!(& $app.Input $s $down 190 10) -or $s.Mode -ne 'Pan') { throw 'Pan hit failed.' }
[void](& $app.Input $s $down 180 360)
[void](& $app.Input $s @{Type='motion'; Action=2; Pointers=1} 216 432)
if ($s.PanX -ne -2 -or $s.PanY -ne -2) { throw 'Pan failed.' }
foreach ($i in 0..($s.TouchAt.Count-1)) { $s.TouchAt[$i] -= 501 }
foreach ($mode in 'Colors','Charset','Grid','Noise','Touch') {
    if (!(& $app.Input $s @{Type='key'; Action=0; KeyCode=22} 0 0)) { throw 'Key missed.' }
    $c.Colors.Clear()
    & $app.Draw $s $c $c.Width $c.Height
    if ($s.Mode -ne $mode -or $s.Animating -ne ($mode -in 'Charset','Noise')) { throw "Mode failed $mode" }
    if ($mode -eq 'Colors' -and ($c.Colors | Sort-Object -Unique).Count -ne 16) { throw 'Palette failed.' }
}
& $app.Draw $s $c 720 360
if ($s.Columns -ne 40 -or $s.Rows -ne 10 -or $other.State.Columns -ne 1) { throw 'Resize or isolation failed.' }
$pinch = @{ Type='motion'; Action=5; Pointers=2; X=30; Y=40; X2=130; Y2=40 }
[void](& $app.Input $s $pinch 0 0)
$pinch.Action=2
$pinch.X2=230
if (!(& $app.Input $s $pinch 0 0) -or $s.Scale -ne 4) { throw 'Pinch zoom failed.' }
& $app.Draw $s $c 720 360
if ($s.Columns -ne 20 -or $s.Rows -ne 5) { throw 'Zoom layout failed.' }
if ($OutputPath) {
    if (!$OutputPath.EndsWith('.canvas.ps1',[StringComparison]::OrdinalIgnoreCase)) { throw 'Choose a *.canvas.ps1 path.' }
    $stream = [IO.File]::Open($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath),'CreateNew','Write')
    try { $stream.Write([Text.Encoding]::UTF8.GetBytes($appText)) } finally { $stream.Dispose() }
}
'PASS CanvasDemo producer, six modes, input, resize, isolation and idle'
