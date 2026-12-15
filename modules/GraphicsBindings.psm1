# Borrow the caller's render target for a single frame on its owning thread.
# PowerPadGraphics takes DIPs. AndroidCanvas takes physical pixel edges.
function Get-GraphicsBindings {
    [CmdletBinding(DefaultParameterSetName='PowerPad')]
    param(
        [Parameter(Mandatory,ParameterSetName='PowerPad')] $PowerPad,
        [Parameter(Mandatory,ParameterSetName='Android')] [IntPtr] $Canvas,
        [Parameter(Mandatory,ParameterSetName='Android')] [single] $Density,
        [Parameter(Mandatory,ParameterSetName='Android')] [System.Management.Automation.PSModuleInfo] $AndroidCanvas
    )
    if ($PSCmdlet.ParameterSetName -eq 'PowerPad') {
        $type = $PowerPad.GetType()
        $fill = $type.GetMethod('Fill',[type[]]@([single],[single],[single],[single],[string],[single])).CreateDelegate(
            [Action[single,single,single,single,string,single]],$PowerPad)
        $clip = $type.GetMethod('Clip',[type[]]@([single],[single],[single],[single])).CreateDelegate(
            [Action[single,single,single,single]],$PowerPad)
        $unclip = $type.GetMethod('Unclip',[type[]]@()).CreateDelegate([Action],$PowerPad)
        return [ordered]@{
            # PowerPadGraphics.FourCorner already binds CreateBitmap and DrawBitmap.
            # Opaque ARGB integers are premultiplied BGRA bytes on little-endian hosts.
            Upload = {
                param($pixels,$width,$height)
                $scratch = $PowerPad.scratch
                $target = $PowerPad.target
                $marshal = [Runtime.InteropServices.Marshal]
                $marshal::WriteInt32($scratch,32,87)
                $marshal::WriteInt32($scratch,36,1)
                $PowerPad.Floats([single[]]@(96,96),40)
                $extent = ([uint64]$height -shl 32) -bor [uint64]$width
                $pin = [Runtime.InteropServices.GCHandle]::Alloc($pixels,[Runtime.InteropServices.GCHandleType]::Pinned)
                try {
                    $type::Check($type::CreateBitmap($type::Slot($target,4),$target,$extent,
                        $pin.AddrOfPinnedObject(),[uint32]($width*4),[IntPtr]::Add($scratch,32),[IntPtr]::Add($scratch,56)))
                }
                finally { $pin.Free() }
                $bitmap = $marshal::ReadIntPtr($scratch,56)
                try {
                    $PowerPad.Floats([single[]]@(0,0,$width,$height))
                    $type::DrawBitmap($type::Slot($target,26),$target,$bitmap,$scratch,1.0,1,[IntPtr]::Zero)
                }
                finally { $type::ReleaseCom($bitmap) }
            }.GetNewClosure()
            Paint = {
                param($x,$y,$w,$h,$argb,$radius)
                $alpha = ($argb -shr 24) -band 255
                if ($alpha -eq 255) { $color = '#'+($argb -band 0xffffff).ToString('X6') }
                else {
                    $opacity = ($alpha/255.0).ToString('R',[Globalization.CultureInfo]::InvariantCulture)
                    $color = 'rgba({0},{1},{2},{3})' -f (($argb -shr 16) -band 255),(($argb -shr 8) -band 255),($argb -band 255),$opacity
                }
                $fill.Invoke($x,$y,$w,$h,$color,$radius)
            }.GetNewClosure()
            Push = { param($x,$y,$w,$h) $clip.Invoke($x,$y,$w,$h); return 0 }.GetNewClosure()
            Pop = { param($token) $unclip.Invoke() }.GetNewClosure()
        }
    }
    if ($Canvas -eq [IntPtr]::Zero -or ![single]::IsFinite($Density) -or $Density -le 0) {
        throw 'Expected a live canvas and positive finite density'
    }
    $commands = $AndroidCanvas.ExportedCommands
    $rect = $commands['Add-CanvasRect']
    $round = $commands['Add-CanvasRoundRect']
    $save = $commands['Save-CanvasState']
    $intersect = $commands['Set-CanvasClip']
    $restore = $commands['Restore-CanvasState']
    if (!$rect -or !$round -or !$save -or !$intersect -or !$restore) { throw 'Incomplete Android Canvas bindings' }
    return [ordered]@{
        Paint = {
            param($x,$y,$w,$h,$argb,$radius)
            $left = $x*$Density
            $top = $y*$Density
            $right = ($x+$w)*$Density
            $bottom = ($y+$h)*$Density
            if ($radius -gt 0) { & $round $Canvas $left $top $right $bottom ($radius*$Density) $argb }
            else { & $rect $Canvas $left $top $right $bottom $argb }
        }.GetNewClosure()
        Push = {
            param($x,$y,$w,$h)
            $token = & $save $Canvas
            try { $null = & $intersect $Canvas ($x*$Density) ($y*$Density) (($x+$w)*$Density) (($y+$h)*$Density) }
            catch { & $restore $Canvas $token; throw }
            return $token
        }.GetNewClosure()
        Pop = { param($token) & $restore $Canvas $token }.GetNewClosure()
    }
}

function New-DrawingSurface {
    param([Parameter(Mandatory)][type] $SurfaceType,[Parameter(Mandatory)][Collections.IDictionary] $Bindings)
    $surface = [Activator]::CreateInstance($SurfaceType)
    foreach ($name in 'Paint','Push','Pop') {
        if (!$Bindings[$name]) { throw "Missing graphics operation $name" }
        $surface.$name = $Bindings[$name]
    }
    if ($Bindings['Upload']) { $surface.Upload = $Bindings['Upload'] }
    return $surface
}
function Get-PscGraphicsType($Api,[string] $Path,[string] $Name) {
    $doc = $api.OpenDocument((Resolve-Path -LiteralPath $Path).ProviderPath)
    $entry = @($doc.Query('Declaration',$Name,'',256) | Where-Object Target -is [Management.Automation.Language.TypeDefinitionAst])
    if ($entry.Count -ne 1) { throw "Expected one $Name declaration" }
    $scope = $entry[0].Target.Parent.Parent
    $names = [string[]]@($scope.EndBlock.Statements.Where({$_ -is [Management.Automation.Language.TypeDefinitionAst]}).Name)
    $image = $api.LowerDeclarations($scope,$names)
    if (@($image.GetReferencedAssemblies() | Where-Object Name -ne 'System.Private.CoreLib').Count) { throw 'Unexpected surface dependency' }
    return $image.GetType($name,$true)
}
Export-ModuleMember -Function Get-GraphicsBindings,New-DrawingSurface,Get-PscGraphicsType
