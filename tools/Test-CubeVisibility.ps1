# Validate occlusion independently of CubeFace.Paint's scanline intersections.
function Test-CubeVisibility($App,[int[]]$Pixels,[int]$Step=11) {
    $stride = $App.Stride
    $height = [int]($Pixels.Length/$stride)
    $best = [double[]]::new($Pixels.Length)
    $owner = [int[]]::new($Pixels.Length)
    $overlap = 0
    for ($n=0;$n -lt $App.Visible;$n++) {
        $face=$App.Faces[$n]
        $x=$face.X; $y=$face.Y; $z=$face.Inverse
        foreach ($i in 1,2) {
            $j=$i+1
            $ax=$x[$i]-$x[0]; $ay=$y[$i]-$y[0]
            $bx=$x[$j]-$x[0]; $by=$y[$j]-$y[0]
            $det=$ax*$by-$ay*$bx
            if ([Math]::Abs($det) -lt 1e-10) { continue }
            $left=[Math]::Max(0,[int][Math]::Floor([Math]::Min($x[0],[Math]::Min($x[$i],$x[$j]))/$Step)*$Step)
            $top=[Math]::Max(0,[int][Math]::Floor([Math]::Min($y[0],[Math]::Min($y[$i],$y[$j]))/$Step)*$Step)
            $right=[Math]::Min([double]$stride,[Math]::Max($x[0],[Math]::Max($x[$i],$x[$j])))
            $bottom=[Math]::Min([double]$height,[Math]::Max($y[0],[Math]::Max($y[$i],$y[$j])))
            for ($row=$top;$row -lt $bottom;$row+=$Step) {
                for ($col=$left;$col -lt $right;$col+=$Step) {
                    $dx=$col+0.5-$x[0]; $dy=$row+0.5-$y[0]
                    $a=($dx*$by-$dy*$bx)/$det
                    $b=($dy*$ax-$dx*$ay)/$det
                    if ($a -lt 0 -or $b -lt 0 -or $a+$b -gt 1) { continue }
                    $value=$z[0]+$a*($z[$i]-$z[0])+$b*($z[$j]-$z[0])
                    $at=$row*$stride+$col
                    if ($best[$at] -gt 0 -and $owner[$at] -ne $n) { $overlap++ }
                    if ($value -gt $best[$at]) { $best[$at]=$value; $owner[$at]=$n }
                }
            }
        }
    }
    for ($row=0;$row -lt $height;$row+=$Step) {
        for ($col=0;$col -lt $stride;$col+=$Step) {
            $at=$row*$stride+$col
            $expected = 0xff111419
            if ($best[$at] -gt 0) { $expected = $App.Faces[$owner[$at]].Color }
            if ($Pixels[$at] -ne $expected -or [Math]::Abs($best[$at]-$App.Depths[$at]) -gt 1e-9 -or
                ($best[$at] -gt 0 -and $owner[$at] -ne $App.Owners[$at])) {
                throw "Occlusion mismatch at ($col,$row), expected face $($owner[$at]), got $($App.Owners[$at])"
            }
        }
    }
    if (!$overlap) { throw 'No overlapping projections sampled' }
    return $overlap
}
