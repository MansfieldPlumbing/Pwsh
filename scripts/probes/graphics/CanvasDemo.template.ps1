# Private CanvasDemo workspace adapter. Build with tools/Test-GraphicsCanvas.ps1.
# The producer and labels come from the frozen CellCanvas source.
$state = @{ Animating = $false; PreviousLeft = $false; Distance = 0.0 }
# @initialization

@{
    State = $state
    Draw = {
        param($state, $canvas, [int]$width, [int]$height)
        if ($width -lt 1 -or $height -lt 1) { return }
        # @producer

        $state.Width = $width
        $state.Height = $height
        $state.Frame++
        $labels = $state.labels
        $watch = [Diagnostics.Stopwatch]::StartNew()
        [void](Build-Cells $width $height)
        $state.LastBuild = $watch.Elapsed.TotalMilliseconds
        $state.Animating = $state.TouchAt.Count -gt 0 -or $state.Mode -in 'Charset','Noise'
        $cw = $width / $state.Columns
        $ch = $height / $state.Rows
        $size = $cw / (Measure-CanvasText 'M' -Size 100) * 100
        $palette = $state.CanvasPalette
        Add-CanvasRect $canvas 0 0 $width $height -Color $palette[0]
        # Batch adjacent cells with the same attributes into monospace runs.
        $run = [Text.StringBuilder]::new()
        for ($row = 0; $row -lt $state.Rows; $row++) {
            $top = $row * $ch
            $offset = $row * $state.Columns
            $x = 0
            while ($x -lt $state.Columns) {
                $first = $x
                $style = $state.Cells[$offset + $x] -shr 16
                [void]$run.Clear()
                do {
                    $cp = $state.Cells[$offset + $x] -band 65535
                    if ($cp) { [void]$run.Append([char]$cp) } else { [void]$run.Append(' ') }
                    $x++
                } while ($x -lt $state.Columns -and ($state.Cells[$offset + $x] -shr 16) -eq $style)
                $bg = $style -shr 8
                if ($bg) { Add-CanvasRect $canvas ($first*$cw) $top ($x*$cw) ($top+$ch) -Color $palette[$bg] }
                $text = $run.ToString()
                if (![string]::IsNullOrWhiteSpace($text)) {
                    Add-CanvasText $canvas $text -X ($first*$cw) -Y ($top+0.79*$ch) -Size $size -Color $palette[$style -band 15]
                }
            }
        }
    }
    Input = {
        param($state, $event, $x, $y)
        # @controls

        $labels = $state.labels
        if ($event.Type -eq 'key') {
            if ($event.Action -ne 0) { return $false }
            $index = $state.CanvasSelectedModeIndex
            switch ($event.KeyCode) {
                21 { $index = ($index + $labels.Count - 1) % $labels.Count }
                22 { $index = ($index + 1) % $labels.Count }
                default { return $false }
            }
            $state.CanvasSelectedModeIndex = $index
            Set-Mode $labels[$index].Mode
            return $true
        }
        if (!$state.Width -or $event.Type -ne 'motion') { return $false }
        if ($event.Pointers -ge 2) {
            $dx = $event.X2 - $event.X
            $dy = $event.Y2 - $event.Y
            $distance = [Math]::Sqrt($dx*$dx + $dy*$dy)
            $state.PreviousLeft = $false
            if ($event.Action -eq 5) { $state.Distance = $distance; $state.InitialScale = $state.Scale }
            if ($event.Action -ne 2 -or $state.Distance -le 0) { return $false }
            $scale = [Math]::Clamp([int]($state.InitialScale*$distance/$state.Distance), 1, 8)
            if ($scale -eq $state.Scale) { return $false }
            $state.Scale = $scale
            return $true
        }
        $state.Distance = 0.0
        if ($event.Action -notin 0,2) {
            $state.LastTouchCell = -1
            $state.PreviousLeft = $false
            return $false
        }
        $cw = $state.Width / $state.Columns
        $ch = $state.Height / $state.Rows
        $col = [int][Math]::Floor($x / $cw)
        $row = [int][Math]::Floor($y / $ch)
        if ($row -eq 0 -and $event.Action -eq 0) {
            $end = 0
            for ($i = 0; $i -lt $labels.Count; $i++) {
                $end += $labels[$i].Text.Length
                if ($col -lt $end) {
                    $state.CanvasSelectedModeIndex = $i
                    Set-Mode $labels[$i].Mode
                    break
                }
            }
        } elseif ($row -gt 0) {
            if ($state.Mode -eq 'Pan' -and $state.PreviousLeft -and $event.Action -eq 2) {
                $state.PanX -= ($x - $state.PreviousX) / $cw
                $state.PanY -= ($y - $state.PreviousY) / $ch
            }
            Add-TouchCell $col $row
        }
        $state.PreviousLeft = $true
        $state.PreviousX = $x
        $state.PreviousY = $y
        return $true
    }
}
