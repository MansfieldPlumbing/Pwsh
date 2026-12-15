# One borrowed frame. Coordinates are logical units, colors are straight ARGB.
class DrawingSurface {
    [Action[single,single,single,single,int,single]] $Paint
    [Func[single,single,single,single,int]] $Push
    [Action[int]] $Pop
    [Action[int[],int,int]] $Upload

    [void] Fill([single] $X,[single] $Y,[single] $Width,[single] $Height,[int] $Color,[single] $Radius) {
        if ($Width -le 0 -or $Height -le 0) { return }
        $limit = [Math]::Min($Width,$Height)*0.5
        $this.Paint.Invoke($X,$Y,$Width,$Height,$Color,[single][Math]::Clamp([double]$Radius,0.0,[double]$limit))
    }

    # Reference presentation for opaque frames on fill-only targets.
    # Use the native bitmap upload path for continuous animation.
    [void] BlitOpaque([int[]] $Pixels,[int] $Width,[int] $Height) {
        if ($Width -le 0 -or $Height -le 0 -or [long]$Width*$Height -ne $Pixels.Length) {
            throw 'Invalid frame dimensions'
        }
        foreach ($pixel in $Pixels) {
            if (($pixel -shr 24) -ne -1) { throw 'Expected an opaque frame' }
        }
        $saved = $this.Push.Invoke(0.0,0.0,$Width,$Height)
        try {
            if ($null -ne $this.Upload) {
                $this.Upload.Invoke($Pixels,$Width,$Height)
                return
            }
            for ($y=0;$y -lt $Height;$y++) {
                $row = $y*$Width
                $x = 0
                while ($x -lt $Width) {
                    $color = $Pixels[$row+$x]
                    $start = $x
                    $x++
                    while ($x -lt $Width -and $Pixels[$row+$x] -eq $color) { $x++ }
                    $this.Paint.Invoke($start,$y,($x-$start),1,$color,0)
                }
            }
        }
        finally { $this.Pop.Invoke($saved) }
    }
}
