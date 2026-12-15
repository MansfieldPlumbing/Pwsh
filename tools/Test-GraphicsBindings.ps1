#requires -Version 7.7
param([Parameter(Mandatory)][string] $PscPath,[Parameter(Mandatory)][string] $PowerPadPath)
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/../modules/GraphicsBindings.psm1" -Force
$api = & $PscPath -Mode Api
$type = Get-PscGraphicsType $api "$PSScriptRoot/../scripts/graphics/DrawingSurface.ps1" DrawingSurface
$cube = [Activator]::CreateInstance((Get-PscGraphicsType $api "$PSScriptRoot/../scripts/graphics/Cube.ps1" PixelApp))
$size = 128
$pixels = [int[]]::new($size*$size)
$null = $cube.Frame($pixels,$size,$size,0.0)
$cube.Pointer(0,1,65,23,0)
$cube.Pointer(2,1,85,23,60)
$null = $cube.Frame($pixels,$size,$size,0.06)
if (!$cube.Held) { throw 'Rear turn missed' }

# Load the actual exported commands in a private module instance. Substitute
# only JNI dispatch, leaving argument binding, paint selection and state intact.
$modulePath=(Resolve-Path "$PSScriptRoot/../modules/AndroidCanvas.psm1").ProviderPath
$tree=[Management.Automation.Language.Parser]::ParseFile($modulePath,[ref]$null,[ref]$null)
$names='Save-CanvasState','Set-CanvasClip','Restore-CanvasState','Add-CanvasRect','Add-CanvasRoundRect'
$commands=$tree.EndBlock.Statements.Where({$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -in $names})
$android=New-Module -ScriptBlock ([scriptblock]::Create($commands.Extent.Text -join [Environment]::NewLine))
$state = @{Pixels=[int[]]::new($pixels.Length);Size=$size;Restore=0;Rects=0}
& $android {
    param($state)
    $script:record=$state
    $script:Paint=[IntPtr]71
    $script:K=@{Save=1;ClipRect=2;SetColor=3;DrawRect=4;DrawRoundRect=5;RestoreToCount=6}
    $script:Jni=@{CallIntMethodA=1;CallBooleanMethodA=2;CallVoidMethodA=3}
    function script:Invoke-JavaCall($fn,$target,$method,$values) {
        $s=$script:record
        if ($method -eq 3) {
            if ($target -ne 71) { throw 'Wrong paint' }
            $s.Color=$values[0]
            return
        }
        if ($target -ne 42) { throw 'Wrong canvas' }
        switch ($method) {
            1 { return 7 }
            2 { $s.Clip=$values; if ($s.FailClip) { throw 'clip failure' }; return $true }
            4 {
                if ($s.FailPaint) { throw 'paint failure' }
                $s.Rects++
                if ($values[4] -ne 71 -or $values[3]-$values[1] -ne 2) { throw 'Invalid span' }
                [Array]::Fill[int]($s.Pixels,$s.Color,[int](($values[1]*$s.Size+$values[0])/2),[int](($values[2]-$values[0])/2))
            }
            5 { $s.Round=$values }
            6 { if ($values[0] -ne 7) { throw 'Wrong save token' }; $s.Restore++ }
            default { throw 'Unexpected JNI method' }
        }
    }
} $state
$bindings=Get-GraphicsBindings -Canvas 42 -Density 2 -AndroidCanvas $android
$surface=New-DrawingSurface $type $bindings
try { $surface.BlitOpaque([int[]]@(0),1,1); throw 'Admitted alpha' }
catch { if ($_.Exception.GetBaseException().Message -ne 'Expected an opaque frame') { throw } }
$surface.Fill(1,2,8,6,0x804080fc,9)
if (($state.Round -join ',') -ne '2,4,18,16,6,6,71' -or $state.Color -ne 0x804080fc) { throw 'Round rect conversion' }
$surface.BlitOpaque($pixels,$size,$size)
if (($state.Clip -join ',') -ne '0,0,256,256' -or $state.Restore -ne 1 -or
    ![Linq.Enumerable]::SequenceEqual[int]($pixels,$state.Pixels)) { throw 'Android pixel mismatch' }
foreach ($op in 'Clip','Paint') {
    $state["Fail$op"]=$true
    try { $surface.BlitOpaque($pixels,$size,$size); throw "Missed $op failure" }
    catch { if ($_.Exception.GetBaseException().Message -ne "$op failure") { throw } }
    $state["Fail$op"]=$false
}
if ($state.Restore -ne 3) { throw 'Unbalanced Android clip' }
"PASS AndroidCanvas JNI recording, $($state.Rects) spans, matching pixels, density, alpha and failure cleanup"

$pad=[Reflection.Assembly]::LoadFrom((Resolve-Path $PowerPadPath).ProviderPath)
$window=$pad.GetType('PowerPadWindow',$true)
$graphics=$pad.GetType('PowerPadGraphics',$true)
$kind=[Runtime.InteropServices.Marshal]::StringToHGlobalUni('STATIC')
try { $hwnd=$window::CreateWindowExW(0,$kind,0,0x80000000L,0,0,256,256,0,0,0,0) }
finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($kind) }
if (!$hwnd) { throw 'No test window' }
try {
    $target=$graphics::new($hwnd,256,256,192)
    try {
        $bindings=Get-GraphicsBindings -PowerPad $target
        $surface=New-DrawingSurface $type $bindings
        $target.Begin('#000000')
        try {
            $surface.Fill(1,2,8,6,0x804080fc,9)
            if (!$surface.Upload) { throw 'Missing Direct2D upload' }
            $surface.BlitOpaque($pixels,$size,$size)
            $surface.Upload=$null
            $surface.BlitOpaque($pixels,$size,$size)
        }
        finally { $target.End() }
        if ($target.TargetLost -or !$target.brushes.ContainsKey('rgba(64,128,252,0.5019607843137255)')) { throw 'Direct2D presentation failed' }
        foreach ($color in [Collections.Generic.HashSet[int]]::new($pixels)) {
            if (!$target.brushes.ContainsKey('#'+($color -band 0xffffff).ToString('X6'))) { throw 'Missing cube brush' }
        }
        "PASS PowerPadGraphics Direct2D, 192 DPI, $($target.brushes.Count) brushes, no target loss"
    }
    finally { $target.Dispose() }
}
finally { $null=$window::DestroyWindow($hwnd) }
