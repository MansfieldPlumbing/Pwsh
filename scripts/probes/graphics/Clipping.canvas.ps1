# Pixel and clip checks adapted from scripts/probes/hardware-canvas/Profile.ps1.
# The workspace owns the surface. This check does not require the pinned icon font.
@{
    State = @{}
    Input = {
        param($state,$event,$x,$y)
        if ($event.Type -ne 'motion' -or $event.Action -notin 0,2) { return $false }
        $state.X = $x
        $state.Y = $y
        return $true
    }
    Draw = {
        param($state,$Canvas,[float]$w,[float]$h)
        $white = ConvertTo-ArgbColor 255 255 255
        $yellow = ConvertTo-ArgbColor 249 241 165
        $green = ConvertTo-ArgbColor 19 161 14
        $blue = ConvertTo-ArgbColor 58 150 221
        Add-CanvasRect $Canvas 0 0 $w $h -Color (ConvertTo-ArgbColor 12 12 12)
        # A tab-shaped control strip is drawn outside any terminal grid.
        Add-CanvasRoundRect $Canvas ($w * .04) ($h * .08) ($w * .46) ($h * .18) 12 -Color $blue
        Add-CanvasRoundRect $Canvas ($w * .50) ($h * .08) ($w * .92) ($h * .18) 12 -Color $yellow
        $ansi = @(@(12,12,12), @(197,15,31), @(19,161,14), @(193,156,0),
                  @(0,55,218), @(136,23,152), @(58,150,221), @(204,204,204))
        for ($i = 0; $i -lt 8; $i++) {
            Add-CanvasRect $Canvas ($w * $i / 8) ($h * .25) ($w * ($i + 1) / 8) ($h * .35) `
                -Color (ConvertTo-ArgbColor $ansi[$i][0] $ansi[$i][1] $ansi[$i][2])
        }
        # Two nested saves exercise translated clipping and both restore levels.
        $outer = Save-CanvasState $Canvas
        try {
            Move-CanvasOrigin $Canvas ($w * .10) ($h * .45)
            [void](Set-CanvasClip $Canvas 0 0 ($w * .80) ($h * .25))
            Add-CanvasRect $Canvas (-$w) (-$h) $w $h -Color $yellow
            $inner = Save-CanvasState $Canvas
            try {
                [void](Set-CanvasClip $Canvas ($w * .20) ($h * .05) ($w * .60) ($h * .15))
                Add-CanvasRect $Canvas (-$w) (-$h) $w $h -Color $blue
            }
            finally { Restore-CanvasState $Canvas $inner }
            Add-CanvasRect $Canvas 0 ($h * .20) ($w * .80) ($h * .25) -Color $green
        }
        finally { Restore-CanvasState $Canvas $outer }
        Add-CanvasRect $Canvas ($w * .02) ($h * .74) ($w * .98) ($h * .77) -Color $white
        Add-CanvasRoundRect $Canvas ($w * .10) ($h * .80) ($w * .50) ($h * .93) 24 -Color $blue
        if ($state.ContainsKey('X')) {
            $radius = [float]([Math]::Min($w,$h) / 40)
            Add-CanvasCircle $Canvas $state.X $state.Y $radius -Color $white
            Add-CanvasCircle $Canvas $state.X $state.Y ($radius * .7) -Color $blue
        }
    }
}
