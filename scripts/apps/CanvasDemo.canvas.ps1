# Private CanvasDemo workspace adapter. Build with tools/Test-GraphicsCanvas.ps1.
# The producer and labels come from the frozen CellCanvas source.
$state = @{ Animating = $false; PreviousLeft = $false; Distance = 0.0 }
if ($null -eq $state.Cells) {
    $state.Cells = [uint32[]]::new(1)
    $state.Columns = 1
    $state.Rows = 1
    $state.Mode = 'Touch'
    $state.CanvasSelectedModeIndex = 0
    $state.Frame = 0
    # Android physical pixels are denser than the donor's 1000 x 650 desktop
    # window. Scale 2 yields a comparable approximately 4,000-cell workload.
    $state.Scale = 2
    $state.PanX = 0.0
    $state.PanY = 0.0
    $state.Dirty = $true
    $state.WasAnimating = $false
    $state.Ready = $false
    $state.Rng = [Random]::new()
    $state.NoiseBytes = [byte[]]::new(2)
    $state.TouchX = [Collections.Generic.List[int]]::new()
    $state.TouchY = [Collections.Generic.List[int]]::new()
    $state.TouchAt = [Collections.Generic.List[long]]::new()
    $state.LastTouchCell = -1
    $state.LastResizeSerial = [uint64]::MaxValue
    $state.LastFps = 0.0
    $state.LastBuild = 0.0
    $state.LastDropped = [uint64]0
    $state.EmitSample = $true
}

$state.labels = @(
    @{ Text = ' 1 TOUCH '; Mode = 'Touch' },
    @{ Text = ' 2 PAN '; Mode = 'Pan' },
    @{ Text = ' 3 COLORS '; Mode = 'Colors' },
    @{ Text = ' 4 GLYPHS '; Mode = 'Charset' },
    @{ Text = ' 5 GRID '; Mode = 'Grid' },
    @{ Text = ' 6 NOISE '; Mode = 'Noise' }
)

$state.CanvasPalette = [int[]]@(
    (ConvertTo-ArgbColor 9 12 18),
    (ConvertTo-ArgbColor 205 49 49),
    (ConvertTo-ArgbColor 13 188 121),
    (ConvertTo-ArgbColor 229 229 16),
    (ConvertTo-ArgbColor 36 114 200),
    (ConvertTo-ArgbColor 188 63 188),
    (ConvertTo-ArgbColor 17 168 205),
    (ConvertTo-ArgbColor 229 229 229),
    (ConvertTo-ArgbColor 102 102 102),
    (ConvertTo-ArgbColor 241 76 76),
    (ConvertTo-ArgbColor 35 209 139),
    (ConvertTo-ArgbColor 245 245 67),
    (ConvertTo-ArgbColor 59 142 234),
    (ConvertTo-ArgbColor 214 112 214),
    (ConvertTo-ArgbColor 41 184 219),
    (ConvertTo-ArgbColor 255 255 255)
)


@{
    State = $state
    Draw = {
        param($state, $canvas, [int]$width, [int]$height)
        if ($width -lt 1 -or $height -lt 1) { return }
        function Put-Text([uint32[]] $Cells, [int] $Columns, [int] $Rows, [int] $X, [int] $Y,
                  [string] $Text, [int] $Foreground, [int] $Background) {
    if ($Y -lt 0 -or $Y -ge $Rows) { return }
    for ($i = 0; $i -lt $Text.Length -and ($X + $i) -lt $Columns; $i++) {
        if (($X + $i) -ge 0) {
            $Cells[$Y * $Columns + $X + $i] = [uint32](($Background -shl 24) -bor ($Foreground -shl 16) -bor [int]$Text[$i])
        }
    }
}

function Build-Cells([int] $ViewWidth, [int] $ViewHeight) {
    $cellWidth = 9 * $state.Scale
    $cellHeight = 18 * $state.Scale
    $columns = [Math]::Clamp([int][Math]::Floor($ViewWidth / $cellWidth), 1, 512)
    $rows = [Math]::Clamp([int][Math]::Floor($ViewHeight / $cellHeight), 2, 512)
    while (($columns * $rows) -gt 262144) { $rows-- }
    $shape = $columns -ne $state.Columns -or $rows -ne $state.Rows
    if ($shape) {
        $state.Columns = $columns
        $state.Rows = $rows
        $state.Cells = [uint32[]]::new($columns * $rows)
        $state.NoiseBytes = [byte[]]::new(2 * $columns * $rows)
    }
    else { [Array]::Clear($state.Cells, 0, $state.Cells.Length) }

    $cells = $state.Cells
    $mode = $state.Mode
    $px = [int][Math]::Floor($state.PanX)
    $py = [int][Math]::Floor($state.PanY)
    $centerX = [int]($columns / 2)
    $centerY = [int]($rows / 2)
    $band = [Math]::Max(1.0, $columns / 16.0)

    # Select the producer once per frame, never once per cell.
    if ($mode -eq 'Grid') {
        for ($y = 1; $y -lt $rows; $y++) {
            $rowAt = $y * $columns
            for ($x = 0; $x -lt $columns; $x++) {
                $cp = 32; $fg = 15; $bg = if ((($x + $y) -band 1) -eq 0) { 8 } else { 0 }
                if ($x -eq 0 -or $y -eq 1 -or $x -eq ($columns - 1) -or $y -eq ($rows - 1)) { $bg = 1; $cp = 35 }
                if (($x % 10) -eq 0 -and (($y - 1) % 5) -eq 0) { $bg = 4; $cp = 79 }
                $cells[$rowAt + $x] = [uint32](($bg -shl 24) -bor ($fg -shl 16) -bor $cp)
            }
        }
    }
    elseif ($mode -eq 'Colors') {
        for ($y = 1; $y -lt $rows; $y++) {
            $rowAt = $y * $columns; $cp = 65 + ($y % 26)
            for ($x = 0; $x -lt $columns; $x++) {
                $bg = [int][Math]::Floor($x / $band) % 16; $fg = ($bg + 8) % 16
                $cells[$rowAt + $x] = [uint32](($bg -shl 24) -bor ($fg -shl 16) -bor $cp)
            }
        }
    }
    elseif ($mode -eq 'Charset') {
        for ($y = 1; $y -lt $rows; $y++) {
            $rowAt = $y * $columns; $fg = ($y % 15) + 1
            for ($x = 0; $x -lt $columns; $x++) {
                $cp = 33 + (($rowAt + $x + $state.Frame) % 94)
                $cells[$rowAt + $x] = [uint32](($fg -shl 16) -bor $cp)
            }
        }
    }
    elseif ($mode -eq 'Noise') {
        # Entropy generation stays in one native call; PowerShell only packs cells.
        $state.Rng.NextBytes($state.NoiseBytes)
        for ($y = 1; $y -lt $rows; $y++) {
            $rowAt = $y * $columns
            for ($x = 0; $x -lt $columns; $x++) {
                $at = $rowAt + $x; $v = $state.NoiseBytes[2 * $at]
                if (($v -band 15) -eq 0) {
                    $cp = 33 + ($v % 90); $fg = $state.NoiseBytes[2 * $at + 1] -band 15
                    $cells[$at] = [uint32](($fg -shl 16) -bor $cp)
                }
            }
        }
    }
    elseif ($mode -eq 'Pan') {
        for ($y = 1; $y -lt $rows; $y++) {
            $rowAt = $y * $columns; $wy = ($y - 1) - $py
            for ($x = 0; $x -lt $columns; $x++) {
                $cp = 32; $fg = 15; $bg = 0; $wx = $x - $px
                if ((([Math]::Abs($wx) -band 1) -eq 0) -eq (([Math]::Abs($wy) -band 1) -eq 0)) { $bg = 8 }
                if ($wx -eq 0 -and $wy -eq 0) { $bg = 4; $cp = 88 }
                elseif (($wx % 10) -eq 0 -and ($wy % 10) -eq 0) { $cp = 43 }
                if ($x -eq $centerX -and $y -eq $centerY) { $bg = 1; $cp = 64 }
                $cells[$rowAt + $x] = [uint32](($bg -shl 24) -bor ($fg -shl 16) -bor $cp)
            }
        }
    }

    # Oldest -> newest: normal last-write-wins makes the newest touch authoritative.
    $now = [Environment]::TickCount64
    for ($i = $state.TouchAt.Count - 1; $i -ge 0; $i--) {
        if (($now - $state.TouchAt[$i]) -ge 500) {
            $state.TouchAt.RemoveAt($i); $state.TouchX.RemoveAt($i); $state.TouchY.RemoveAt($i)
        }
    }
    for ($i = 0; $i -lt $state.TouchAt.Count; $i++) {
        $age = $now - $state.TouchAt[$i]
        if ($age -lt 100) { $bg = 14; $fg = 0; $cp = 88 }
        elseif ($age -lt 300) { $bg = 6; $fg = 15; $cp = 120 }
        else { $bg = 8; $fg = 15; $cp = 46 }
        $at = $state.TouchY[$i] * $columns + $state.TouchX[$i]
        if ($at -ge 0 -and $at -lt $cells.Length) { $cells[$at] = [uint32](($bg -shl 24) -bor ($fg -shl 16) -bor $cp) }
    }

    if ($mode -eq 'Touch') {
        Put-Text $cells $columns $rows 3 3 ' CANVAS HOST: ANDROID CANVAS ' 15 4
        $status = if ($state.TouchX.Count) {
            ' COORDS: [X:{0:D3} Y:{1:D3}] ' -f $state.TouchX[$state.TouchX.Count - 1], $state.TouchY[$state.TouchY.Count - 1]
        } else { ' WAITING FOR INPUT... ' }
        Put-Text $cells $columns $rows 3 5 $status 10 0
    }

    # Toolbar is itself cells; click ranges are reconstructed from these labels.
    $toolbarX = 0
    for ($buttonIndex = 0; $buttonIndex -lt $labels.Count; $buttonIndex++) {
        $button = $labels[$buttonIndex]
        $focused = $buttonIndex -eq $state.CanvasSelectedModeIndex
        $active = $button.Mode -eq $mode
        Put-Text $cells $columns $rows $toolbarX 0 $button.Text `
            $(if ($focused) { 15 } elseif ($active) { 14 } else { 7 }) `
            $(if ($focused) { 4 } elseif ($active) { 8 } else { 8 })
        $toolbarX += $button.Text.Length
    }
    if ($toolbarX -lt $columns) {
        $telemetry = ' {0}x{1} {2:0}fps {3:0.0}ms D{4} ' -f $columns, $rows, $state.LastFps, $state.LastBuild, $state.LastDropped
        Put-Text $cells $columns $rows $toolbarX 0 $telemetry 8 0
    }
    return $shape
}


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
        function Set-Mode([string] $Mode) {
    $wasAnimated = $state.Mode -in @('Charset', 'Noise')
    $state.Mode = $Mode
    $isAnimated = $Mode -in @('Charset', 'Noise')
    if ($wasAnimated -and -not $isAnimated) { $state.WasAnimating = $true }
    $state.Dirty = $true
    $state.EmitSample = $true
}

function Add-TouchCell([int] $X, [int] $Y) {
    if ($X -lt 0 -or $X -ge $state.Columns -or $Y -lt 1 -or $Y -ge $state.Rows) { return }
    $cell = $Y * $state.Columns + $X
    if ($cell -eq $state.LastTouchCell) { return }
    $state.LastTouchCell = $cell
    $state.TouchX.Add($X)
    $state.TouchY.Add($Y)
    $state.TouchAt.Add([Environment]::TickCount64)
    $state.Dirty = $true
}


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
