# Cube study adapted from the supplied Rubiks.ps1 (Math3D and RubiksCube).
# The portable core is free of Android, drawing context and runspace references.
class RubiksVec2 {
    [double] $X
    [double] $Y

    RubiksVec2([double] $x, [double] $y) {
        $this.X = $x; $this.Y = $y
    }
}

class RubiksVec3 {
    [double] $X
    [double] $Y
    [double] $Z

    RubiksVec3([double] $x, [double] $y, [double] $z) {
        $this.X = $x; $this.Y = $y; $this.Z = $z
    }

    [RubiksVec3] Add([RubiksVec3] $v) {
        return [RubiksVec3]::new($this.X + $v.X, $this.Y + $v.Y, $this.Z + $v.Z)
    }

    [RubiksVec3] Sub([RubiksVec3] $v) {
        return [RubiksVec3]::new($this.X - $v.X, $this.Y - $v.Y, $this.Z - $v.Z)
    }

    [RubiksVec3] Cross([RubiksVec3] $v) {
        return [RubiksVec3]::new(
            $this.Y * $v.Z - $this.Z * $v.Y,
            $this.Z * $v.X - $this.X * $v.Z,
            $this.X * $v.Y - $this.Y * $v.X
        )
    }

    [double] Dot([RubiksVec3] $v) {
        return $this.X * $v.X + $this.Y * $v.Y + $this.Z * $v.Z
    }

    [double] Length() {
        return [Math]::Sqrt($this.X * $this.X + $this.Y * $this.Y + $this.Z * $this.Z)
    }

    [RubiksVec3] Normalize() {
        $l = $this.Length()
        if ($l -gt 0.0) { return [RubiksVec3]::new($this.X / $l, $this.Y / $l, $this.Z / $l) }
        return [RubiksVec3]::new(0, 0, 0)
    }
}

class RubiksMat4 {
    [double[]] $M

    RubiksMat4() {
        $this.M = [double[]]@(
            1,0,0,0,
            0,1,0,0,
            0,0,1,0,
            0,0,0,1
        )
    }

    RubiksMat4([double[]] $m) {
        if ($null -eq $m -or $m.Length -ne 16) { throw 'RubiksMat4 requires 16 values.' }
        $this.M = [double[]]::new(16)
        [Array]::Copy($m, $this.M, 16)
    }

    static [RubiksMat4] Identity() { return [RubiksMat4]::new() }

    static [RubiksMat4] RotationX([double] $angle) {
        $c = [Math]::Cos($angle); $s = [Math]::Sin($angle)
        return [RubiksMat4]::new([double[]]@(
            1,0,0,0,
            0,$c,-$s,0,
            0,$s,$c,0,
            0,0,0,1
        ))
    }

    static [RubiksMat4] RotationY([double] $angle) {
        $c = [Math]::Cos($angle); $s = [Math]::Sin($angle)
        return [RubiksMat4]::new([double[]]@(
            $c,0,$s,0,
            0,1,0,0,
            -$s,0,$c,0,
            0,0,0,1
        ))
    }

    static [RubiksMat4] RotationZ([double] $angle) {
        $c = [Math]::Cos($angle); $s = [Math]::Sin($angle)
        return [RubiksMat4]::new([double[]]@(
            $c,-$s,0,0,
            $s,$c,0,0,
            0,0,1,0,
            0,0,0,1
        ))
    }

    static [RubiksMat4] Translation([double] $x, [double] $y, [double] $z) {
        return [RubiksMat4]::new([double[]]@(
            1,0,0,$x,
            0,1,0,$y,
            0,0,1,$z,
            0,0,0,1
        ))
    }

    static [RubiksMat4] Multiply([RubiksMat4] $a, [RubiksMat4] $b) {
        [double[]] $out = [double[]]::new(16)
        for ($row = 0; $row -lt 4; $row++) {
            for ($col = 0; $col -lt 4; $col++) {
                $out[$row * 4 + $col] =
                    $a.M[$row * 4 + 0] * $b.M[0 * 4 + $col] +
                    $a.M[$row * 4 + 1] * $b.M[1 * 4 + $col] +
                    $a.M[$row * 4 + 2] * $b.M[2 * 4 + $col] +
                    $a.M[$row * 4 + 3] * $b.M[3 * 4 + $col]
            }
        }
        return [RubiksMat4]::new($out)
    }

    static [RubiksVec3] TransformPoint([RubiksMat4] $mat, [RubiksVec3] $v) {
        return [RubiksVec3]::new(
            $v.X * $mat.M[0] + $v.Y * $mat.M[1] + $v.Z * $mat.M[2] + $mat.M[3],
            $v.X * $mat.M[4] + $v.Y * $mat.M[5] + $v.Z * $mat.M[6] + $mat.M[7],
            $v.X * $mat.M[8] + $v.Y * $mat.M[9] + $v.Z * $mat.M[10] + $mat.M[11]
        )
    }

    [void] Snap() {
        for ($i = 0; $i -lt 16; $i++) { $this.M[$i] = [Math]::Round($this.M[$i]) }
    }
}

class RubiksCubie {
    [RubiksVec3] $GridPos
    [RubiksMat4] $Orientation
    [int[]] $Colors

    RubiksCubie([int] $x, [int] $y, [int] $z, [int[]] $faceColors, [int] $plasticColor) {
        $this.GridPos = [RubiksVec3]::new($x, $y, $z)
        $this.Orientation = [RubiksMat4]::Identity()
        $this.Colors = [int[]]@(
            $(if ($y -eq  1) { $faceColors[0] } else { $plasticColor }),
            $(if ($y -eq -1) { $faceColors[1] } else { $plasticColor }),
            $(if ($x -eq  1) { $faceColors[2] } else { $plasticColor }),
            $(if ($x -eq -1) { $faceColors[3] } else { $plasticColor }),
            $(if ($z -eq  1) { $faceColors[4] } else { $plasticColor }),
            $(if ($z -eq -1) { $faceColors[5] } else { $plasticColor })
        )
    }
}

class RubiksTwist {
    [int] $Axis
    [int] $Layer
    [int] $Dir

    RubiksTwist([int] $axis, [int] $layer, [int] $dir) {
        $this.Axis = $axis; $this.Layer = $layer; $this.Dir = $dir
    }
}

class CubeFace {
    [double[]] $X = [double[]]::new(4)
    [double[]] $Y = [double[]]::new(4)
    [double[]] $Inverse = [double[]]::new(4)
    [int] $Color
    [RubiksCubie] $Piece
    [RubiksVec3] $Normal

    [bool] Hit([double] $Px,[double] $Py) {
        $inside = $false
        for ($i=0;$i -lt 4;$i++) {
            $j=($i+1) -band 3
            if (($this.Y[$i] -gt $Py) -eq ($this.Y[$j] -gt $Py)) { continue }
            if ($Px -lt $this.X[$i]+($this.X[$j]-$this.X[$i])*($Py-$this.Y[$i])/($this.Y[$j]-$this.Y[$i])) {
                $inside = !$inside
            }
        }
        return $inside
    }

    # Fill a projected convex face at pixel centers. The inset keeps the
    # plastic seam visible at different presentation scales.
    [void] Paint([int[]] $Pixels,[int] $Width,[int] $Height,[double[]] $ZBuffer,[int[]] $Owners,[int] $Index) {
        $lo = $this.Y[0]; $hi = $lo
        for ($i=1;$i -lt 4;$i++) {
            $lo = [Math]::Min($lo,$this.Y[$i])
            $hi = [Math]::Max($hi,$this.Y[$i])
        }
        $first = [Math]::Max(0,[int][Math]::Ceiling($lo-0.5))
        $last = [Math]::Min($Height,[int][Math]::Ceiling($hi-0.5))
        for ($row=$first; $row -lt $last; $row++) {
            $scan = $row+0.5
            $left = 1.0e9; $right = -1.0e9
            $nearLeft = 0.0; $nearRight = 0.0
            for ($i=0;$i -lt 4;$i++) {
                $j = ($i+1) -band 3
                $a = $this.Y[$i]; $b = $this.Y[$j]
                if (($a -le $scan) -eq ($b -le $scan)) { continue }
                $t = ($scan-$a)/($b-$a)
                $crossing = $this.X[$i]+$t*($this.X[$j]-$this.X[$i])
                $z = $this.Inverse[$i]+$t*($this.Inverse[$j]-$this.Inverse[$i])
                if ($crossing -lt $left) { $left=$crossing; $nearLeft=$z }
                if ($crossing -gt $right) { $right=$crossing; $nearRight=$z }
            }
            $begin = [Math]::Max(0,[int][Math]::Ceiling($left-0.5))
            $end = [Math]::Min($Width,[int][Math]::Ceiling($right-0.5))
            $offset = $row*$Width
            if ($begin -ge $end) { continue }
            # Reciprocal camera depth varies linearly across a projected plane.
            $step = ($nearRight-$nearLeft)/($right-$left)
            $value = $nearLeft+($begin+0.5-$left)*$step
            for ($col=$begin;$col -lt $end;$col++) {
                $at = $offset+$col
                if ($value -gt $ZBuffer[$at]) {
                    $ZBuffer[$at] = $value
                    $Owners[$at] = $Index
                    $Pixels[$at] = $this.Color
                }
                $value += $step
            }
        }
    }
}

class PixelApp {
    [RubiksCubie[]] $Cubies = [RubiksCubie[]]::new(27)
    [RubiksVec3[]] $Vertices
    [CubeFace[]] $Faces = [CubeFace[]]::new(162)
    [RubiksVec3] $Light
    [RubiksTwist] $Move
    [double] $Elapsed
    [double] $Travel
    [double] $TriggerX
    [double] $TriggerY
    [double] $Fraction
    [double] $Target
    [bool] $Held
    [double] $Yaw
    [bool] $Spin

    PixelApp() {
        $this.Light = [RubiksVec3]::new(-0.5,0.8,0.5).Normalize()
        $half = 0.48
        $this.Vertices = [RubiksVec3[]]@(
            [RubiksVec3]::new(-$half,$half,$half), [RubiksVec3]::new($half,$half,$half), [RubiksVec3]::new($half,$half,-$half), [RubiksVec3]::new(-$half,$half,-$half),
            [RubiksVec3]::new(-$half,-$half,-$half), [RubiksVec3]::new($half,-$half,-$half), [RubiksVec3]::new($half,-$half,$half), [RubiksVec3]::new(-$half,-$half,$half),
            [RubiksVec3]::new($half,-$half,$half), [RubiksVec3]::new($half,-$half,-$half), [RubiksVec3]::new($half,$half,-$half), [RubiksVec3]::new($half,$half,$half),
            [RubiksVec3]::new(-$half,-$half,-$half), [RubiksVec3]::new(-$half,-$half,$half), [RubiksVec3]::new(-$half,$half,$half), [RubiksVec3]::new(-$half,$half,-$half),
            [RubiksVec3]::new(-$half,-$half,$half), [RubiksVec3]::new($half,-$half,$half), [RubiksVec3]::new($half,$half,$half), [RubiksVec3]::new(-$half,$half,$half),
            [RubiksVec3]::new($half,-$half,-$half), [RubiksVec3]::new(-$half,-$half,-$half), [RubiksVec3]::new(-$half,$half,-$half), [RubiksVec3]::new($half,$half,-$half)
        )
        for ($i=0;$i -lt 162;$i++) { $this.Faces[$i] = [CubeFace]::new() }
        $this.Reset()
    }

    [string[]] Labels() {
        return [string[]]@('Cube','Top','Right','Front','Spin','Reset')
    }

    [void] Reset() {
        $colors = [int[]]@(0xFFFFFF,0xFFD500,0xB90000,0xFF5900,0x009B48,0x0045AD)
        $i = 0
        for ($x=-1;$x -le 1;$x++) {
            for ($y=-1;$y -le 1;$y++) {
                for ($z=-1;$z -le 1;$z++) {
                    $this.Cubies[$i] = [RubiksCubie]::new($x,$y,$z,$colors,0x1A1A1A)
                    $i++
                }
            }
        }
        $this.Primary = -1
        $this.Grab = $null
        $this.Held = $false
        $this.Pitch = 0.45
        $this.Yaw = -0.55
        $this.Move = $null
        $this.Spin = $false
        $this.Elapsed = 0.0
    }

    [int] $Visible
    [double[]] $Depths
    [int[]] $Owners
    [int] $Stride
    [int] $Primary = -1
    [double] $StartX
    [double] $StartY
    [double] $Pitch = 0.45
    [RubiksCubie] $Grab
    [RubiksVec3] $DragNormal

    [bool] Key([int] $Code,[int] $Action,[int] $Meta) {
        $cmd = 0
        if ($Code -eq 19 -or $Code -eq 48) { $cmd = 1 }
        if ($Code -eq 22 -or $Code -eq 46) { $cmd = 2 }
        if ($Code -eq 20 -or $Code -eq 34) { $cmd = 3 }
        if ($Code -eq 62) { $cmd = 4 }
        if ($Code -eq 67) { $cmd = 5 }
        if ($cmd -eq 0 -or $Meta -ne 0) { return $false }
        if ($Action -eq 0) { $this.Input($cmd) }
        return $true
    }

    [void] Pointer([int] $Action,[int] $Id,[double] $X,[double] $Y,[long] $TimeMs) {
        if ($Action -eq 3 -or (($Action -eq 1 -or $Action -eq 6) -and $Id -eq $this.Primary)) {
            if ($this.Held) {
                if ($Action -ne 3) { $this.Track($X-$this.StartX,$Y-$this.StartY) }
                $this.Target = [Math]::Round($this.Fraction)
                if ($Action -eq 3) { $this.Target = 0.0 }
                $this.Held = $false
                $this.Elapsed = 0.0
            }
            $this.Primary = -1
            $this.Grab = $null
            return
        }
        if ($Action -eq 0) {
            if ($null -ne $this.Move) { return }
            $this.Primary = $Id
            $this.StartX = $X
            $this.StartY = $Y
            $this.Grab = $null
            $this.Spin = $false
            if ($X -ge 0 -and $X -lt $this.Stride -and $Y -ge 0 -and $Y*$this.Stride -lt $this.Owners.Length) {
                $at = [int][Math]::Floor($Y)*$this.Stride+[int][Math]::Floor($X)
                if ($this.Depths[$at] -gt 0.0) {
                    $face = $this.Faces[$this.Owners[$at]]
                    $this.Grab = $face.Piece
                    $this.DragNormal = $face.Normal
                }
            }
            return
        }
        if ($Id -ne $this.Primary -or $Action -ne 2) { return }
        $dx = $X-$this.StartX; $dy = $Y-$this.StartY
        if ($null -eq $this.Grab) {
            $this.Yaw += $dx * 0.01
            $this.Pitch = [Math]::Clamp($this.Pitch+$dy*0.01,-1.45,1.45)
            $this.StartX = $X; $this.StartY = $Y
            return
        }
        if ($this.Held) { $this.Track($dx,$dy); return }
        if ($dx*$dx+$dy*$dy -lt 64.0) { return }
        # Rubiks.ps1: choose the strongest projected tangent and use the
        # world-space cross product to identify the touched slice.
        $view = [RubiksMat4]::Multiply([RubiksMat4]::RotationX($this.Pitch),[RubiksMat4]::RotationY($this.Yaw))
        $best = 0.0
        $axes = [RubiksVec3[]]@([RubiksVec3]::new(1,0,0),[RubiksVec3]::new(0,1,0),[RubiksVec3]::new(0,0,1))
        foreach ($axis in $axes) {
            if ([Math]::Abs($this.DragNormal.Dot($axis)) -gt 0.5) { continue }
            $projected = [RubiksMat4]::TransformPoint($view,$axis)
            $dot = $dx*$projected.X-$dy*$projected.Y
            if ([Math]::Abs($dot) -le $best) { continue }
            $best = [Math]::Abs($dot)
            $turn = $this.DragNormal.Cross($axis)
            $pos = $this.Grab.GridPos
            $sign = [Math]::Sign($dot)
            if ([Math]::Abs($turn.X) -gt 0.5) { $this.Move = [RubiksTwist]::new(0,[int]$pos.X,$sign*[Math]::Sign($turn.X)) }
            elseif ([Math]::Abs($turn.Y) -gt 0.5) { $this.Move = [RubiksTwist]::new(1,[int]$pos.Y,$sign*[Math]::Sign($turn.Y)) }
            else { $this.Move = [RubiksTwist]::new(2,[int]$pos.Z,$sign*[Math]::Sign($turn.Z)) }
        }
        if ($null -eq $this.Move) { return }
        # Match Rubiks.ps1. Project onto the initial drag direction, including reversal.
        $length = [Math]::Sqrt($dx*$dx+$dy*$dy)
        $this.TriggerX = $dx/$length
        $this.TriggerY = $dy/$length
        $this.Held = $true
        $this.Track($dx,$dy)
    }

    [void] Track([double] $DX,[double] $DY) {
        $this.Fraction = [Math]::Clamp(($DX*$this.TriggerX+$DY*$this.TriggerY)/$this.Travel,-1.0,1.0)
    }

    [void] Input([int] $Command) {
        if ($Command -eq 5) { $this.Reset(); return }
        if ($Command -le 0 -or $this.Primary -ge 0) { return }
        if ($Command -eq 4) { $this.Spin = !$this.Spin; return }
        if ($null -ne $this.Move) { return }
        $this.Fraction = 0.0
        $this.Target = 1.0
        if ($Command -eq 1) { $this.Move = [RubiksTwist]::new(1,1,-1) }
        if ($Command -eq 2) { $this.Move = [RubiksTwist]::new(0,1,-1) }
        if ($Command -eq 3) { $this.Move = [RubiksTwist]::new(2,1,-1) }
        $this.Elapsed = 0.0
    }

    [bool] Frame([int[]] $Pixels,[int] $Width,[int] $Height,[double] $Seconds) {
        $this.Travel = [Math]::Min($Width,$Height)*0.30
        if ($this.Spin) { $this.Yaw += $Seconds * 0.85 }
        $view = [RubiksMat4]::Multiply([RubiksMat4]::RotationX($this.Pitch),[RubiksMat4]::RotationY($this.Yaw))
        $rot = [RubiksMat4]::Identity()
        $done = $false
        if ($null -ne $this.Move) {
            $progress = $this.Fraction
            if (!$this.Held) {
                $duration = 0.09 + 0.25*[Math]::Abs($this.Target-$this.Fraction)
                $this.Elapsed = [Math]::Min(1.0,$this.Elapsed + $Seconds / $duration)
                $progress += ($this.Target-$this.Fraction)*$this.Elapsed*$this.Elapsed*(3.0-2.0*$this.Elapsed)
                $done = $this.Elapsed -ge 1.0
            }
            $angle = $this.Move.Dir * [Math]::PI * 0.5 * $progress
            if ($this.Move.Axis -eq 0) { $rot = [RubiksMat4]::RotationX($angle) }
            elseif ($this.Move.Axis -eq 1) { $rot = [RubiksMat4]::RotationY($angle) }
            else { $rot = [RubiksMat4]::RotationZ($angle) }
            if ($done) { $rot.Snap() }
        }
        $count = 0
        $focal = [Math]::Min($Width,$Height) * 1.92
        $eye = [RubiksVec3]::new(0,0,10.0)
        $points = [RubiksVec3[]]::new(4)
        foreach ($piece in $this.Cubies) {
            $p = $piece.GridPos
            $model = [RubiksMat4]::Multiply([RubiksMat4]::Translation($p.X,$p.Y,$p.Z),$piece.Orientation)
            if ($null -ne $this.Move) {
                $layer = $p.X
                if ($this.Move.Axis -eq 1) { $layer = $p.Y }
                if ($this.Move.Axis -eq 2) { $layer = $p.Z }
                if ($layer -eq $this.Move.Layer) {
                    $model = [RubiksMat4]::Multiply($rot,$model)
                    if ($done) {
                        $piece.GridPos = [RubiksMat4]::TransformPoint($rot,$p)
                        $piece.Orientation = [RubiksMat4]::Multiply($rot,$piece.Orientation)
                        $piece.Orientation.Snap()
                    }
                }
            }
            $mv = [RubiksMat4]::Multiply($view,$model)
            for ($f=0;$f -lt 6;$f++) {
                for ($k=0;$k -lt 4;$k++) {
                    $points[$k] = [RubiksMat4]::TransformPoint($mv,$this.Vertices[4*$f+$k])
                }
                $normal = $points[1].Sub($points[0]).Cross($points[2].Sub($points[0])).Normalize()
                if ($normal.Dot($eye.Sub($points[0])) -le 0.0) { continue }
                $face = $this.Faces[$count]
                $face.Piece = $piece
                $face.Normal = [RubiksVec3]::new(
                    $normal.X*$view.M[0]+$normal.Y*$view.M[4]+$normal.Z*$view.M[8],
                    $normal.X*$view.M[1]+$normal.Y*$view.M[5]+$normal.Z*$view.M[9],
                    $normal.X*$view.M[2]+$normal.Y*$view.M[6]+$normal.Z*$view.M[10])
                $shade = 0.45 + 0.55 * [Math]::Max(0.0,$normal.Dot($this.Light))
                $rgb = $piece.Colors[$f]
                $red = [int]((($rgb -shr 16) -band 255)*$shade)
                $green = [int]((($rgb -shr 8) -band 255)*$shade)
                $blue = [int](($rgb -band 255)*$shade)
                $face.Color = 0xff000000 -bor ($red -shl 16) -bor ($green -shl 8) -bor $blue
                for ($k=0;$k -lt 4;$k++) {
                    $depth = $eye.Z-$points[$k].Z
                    $face.Inverse[$k] = 1.0/$depth
                    $face.X[$k] = $Width*0.5 + $points[$k].X*$focal/$depth
                    $face.Y[$k] = $Height*0.5 - $points[$k].Y*$focal/$depth
                }
                $count++
            }
        }
        if ($null -eq $this.Depths -or $this.Depths.Length -ne $Pixels.Length) {
            $this.Depths = [double[]]::new($Pixels.Length)
            $this.Owners = [int[]]::new($Pixels.Length)
        }
        $this.Stride = $Width
        for ($i=0;$i -lt $Pixels.Length;$i++) { $Pixels[$i]=0xff111419; $this.Depths[$i]=0.0 }
        for ($i=0;$i -lt $count;$i++) { $this.Faces[$i].Paint($Pixels,$Width,$Height,$this.Depths,$this.Owners,$i) }
        $this.Visible = $count
        if ($done) { $this.Move = $null }
        return $this.Spin -or (!$this.Held -and $null -ne $this.Move)
    }
}
