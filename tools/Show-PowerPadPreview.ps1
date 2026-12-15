#requires -Version 7.7
# The PowerPad window owns its pump. Escape or Alt+F4 exits.
param(
    [Parameter(Mandatory)][string] $PscPath,
    [Parameter(Mandatory)][string] $PowerPadPath,
    [string] $Source="$PSScriptRoot/../scripts/graphics/Cube.ps1",
    [ValidateRange(0,3600)][int] $Seconds=0
)
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/../modules/GraphicsBindings.psm1" -Force
$api=& $PscPath -Mode Api
$surfaceType=Get-PscGraphicsType $api "$PSScriptRoot/../scripts/graphics/DrawingSurface.ps1" DrawingSurface
$app=[Activator]::CreateInstance((Get-PscGraphicsType $api $Source PixelApp))
$pad=[Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $PowerPadPath).ProviderPath)
$windowType=$pad.GetType('PowerPadWindow',$true)
$renderer=$pad.GetType('PowerPadGraphics',$true)
$size=512
$pixels=[int[]]::new($size*$size)
$window=$windowType::new(768,768,$app.Labels()[0])
try {
    $info=$window.Info()
    $width=$info.Width
    $height=$info.Height
    $target=$renderer::new($window.Handle(),$width,$height,96)
    try {
        $surface=New-DrawingSurface $surfaceType (Get-GraphicsBindings -PowerPad $target)
        $dirty=$true
        $drag=$false
        $frames=0
        $window.Show()
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $last=0.0
        $side=[Math]::Min($width,$height)
        :loop while (!$Seconds -or $timer.Elapsed.TotalSeconds -lt $Seconds) {
            foreach ($event in $window.Drain()) {
                if ($event.Kind -eq 'close' -or ($event.Message -eq 256 -and $event.W -eq 27)) { break loop }
                if ($event.Kind -in 'paint','resize') { $dirty=$true }
                if ($event.Kind -eq 'captureChanged' -and $drag) {
                    $app.Pointer(3,-1,0,0,$timer.ElapsedMilliseconds)
                    $drag=$false
                    $dirty=$true
                }
                if ($event.Kind -ne 'input') { continue }
                if ($event.Message -eq 256) {
                    $key=@{32=62;8=67;84=48;82=46;70=34}[[int]$event.W]
                    if ($key -and $app.Key($key,0,0)) { $dirty=$true }
                }
                if ($event.Message -eq 513) { $drag=$true }
                if (!$drag -or $event.Message -notin 512,513,514) { continue }
                $x=(($event.L -band 65535) -bxor 32768)-32768
                $y=((($event.L -shr 16) -band 65535) -bxor 32768)-32768
                $phase=@{513=0;512=2;514=1}[[int]$event.Message]
                $app.Pointer($phase,0,($x-($width-$side)/2)*$size/$side,($y-($height-$side)/2)*$size/$side,$timer.ElapsedMilliseconds)
                if ($phase -eq 1) { $drag=$false }
                $dirty=$true
            }
            $info=$window.Info()
            if (!$info.Alive) { break }
            if ($info.Minimized -or !$dirty -or $info.Width -le 0 -or $info.Height -le 0) { Start-Sleep -Milliseconds 12; continue }
            $width=$info.Width
            $height=$info.Height
            $side=[Math]::Min($width,$height)
            $dpi=[single](96*$side/$size)
            if (!$frames -or $width -ne $oldWidth -or $height -ne $oldHeight) {
                $target.Resize($width,$height,$dpi)
                $oldWidth=$width
                $oldHeight=$height
            }
            $now=$timer.Elapsed.TotalSeconds
            $dirty=$app.Frame($pixels,$size,$size,[Math]::Min(0.05,$now-$last))
            $last=$now
            $target.Begin('#000000')
            try {
                $method=$renderer::Slot($target.target,30)
                $target.Floats([single[]]@(1,0,0,1,(($width-$side)*0.5*$size/$side),(($height-$side)*0.5*$size/$side)))
                $renderer::SetTransform($method,$target.target,$target.scratch)
                $surface.BlitOpaque($pixels,$size,$size)
            }
            finally { $target.End() }
            if ($target.TargetLost) { throw 'Preview lost its Direct2D target' }
            $frames++
        }
        "Presented $frames frames via PowerPadGraphics"
    }
    finally { $target.Dispose() }
}
finally { $window.Dispose() }
