# Exercise the same model and packed frame used by AndroidCanvas, without a PTY.
$ErrorActionPreference = 'Stop'
$consoleModule = Import-Module (Join-Path $PSScriptRoot '../modules/Console.psm1') -Force -PassThru

function Assert-Value($actual, $expected, $name) {
    if ($actual -cne $expected) { throw "$name expected <$expected>, got <$actual>" }
}

function Assert-Screen([string[]] $lines) {
    $frame = New-ConsoleFrame $model
    [void]$model.Compose($frame)
    Assert-Value $model.GetRows() $lines.Length 'rows'
    for ($r = 0; $r -lt $lines.Length; $r++) {
        $line = ''
        $wide = $false
        for ($c = 0; $c -lt $model.GetCols(); $c++) {
            $word = $frame[3*($r*$model.GetCols()+$c)]
            $width = ($word -shr 21) -band 3
            Assert-Value ($width -eq 0) $wide "wide pair at ($r,$c)"
            $wide = $width -eq 2
            $scalar = $word -band 0x1fffff
            if ($scalar) { $line += [char]::ConvertFromUtf32($scalar) }
            elseif ($width) { $line += ' ' }
        }
        Assert-Value $wide $false "truncated pair at $r"
        Assert-Value $line.TrimEnd() $lines[$r] "row $r"
    }
}

# Drive the actual parser through every possible transport boundary.
$parserCheck = & $consoleModule {
    $bytes = [Text.Encoding]::UTF8.GetBytes("`e[38;5;123m`u{1f642}`e]0;title`e\X")
    for ($split = 0; $split -le $bytes.Length; $split++) {
        $parser = [ConsoleParser]::new()
        $first = [byte[]]::new($split)
        $last = [byte[]]::new($bytes.Length - $split)
        [Array]::Copy($bytes, $first, $first.Length)
        [Array]::Copy($bytes, $split, $last, 0, $last.Length)
        $actions = $parser.Feed($first, $first.Length, $false)
        $actions.AddRange($parser.Feed($last, $last.Length, $true))
        if ($actions.Count -ne 4 -or $actions[0].Kind -ne [ConsoleActionKind]::Csi -or
            ($actions[0].Params -join ',') -cne '38,5,123' -or $actions[0].Final -ne 0x6d -or
            $actions[1].Code -ne 0x1f642 -or $actions[2].Kind -ne [ConsoleActionKind]::Osc -or
            ($actions[2].Data -join ',') -cne '48,59,116,105,116,108,101' -or $actions[3].Code -ne 88) { return $false }
    }
    return $true
}
Assert-Value $parserCheck $true 'typed UTF-8 and VT actions across transport boundaries'

$model = New-ConsoleModel 5 3
Assert-Value $model.Terminal $null 'regular model'
$model.Write('Output', "`e[31mOK`e[m")
$frame = New-ConsoleFrame $model
[void]$model.Compose($frame)
Assert-Value $frame[1] 0x01000001 'transcript color'
$model.StartTerminal()
$t = $model.Terminal
Assert-Value ($t.Feed("`e[18t")) "`e[8;3;5t" 'window size'
Assert-Value ($t.Feed("`e]11;?`a")) "`e]11;rgb:0c0c/0c0c/0c0c`e\" 'default background'
Assert-Value ($t.Feed("`e]10;?`e\")) "`e]10;rgb:cccc/cccc/cccc`e\" 'default foreground'
Assert-Value ($t.Feed("`e]52;c;?`a")) '' 'ignore clipboard queries'
Assert-Value ($t.Feed("hello`e[6n")) "`e[1;5R" 'pending wrap'
[void]$t.Feed("!`e[2;")
Assert-Value ($t.Feed("3H`e[38;2;1;2;3mX`e[m`e[6n`e[5n")) "`e[2;4R`e[0n" 'split CSI and replies'
Assert-Screen @('hello','! X','')
$cursor = $model.Compose($frame)
Assert-Value $frame[22] 0x02010203 'RGB'
Assert-Value $cursor.Visible $true 'cursor'
Assert-Value (($frame[24] -shr 23) -band 8) 8 'inverse cursor'
[void]$t.Feed("`e[?25l`e[?1049h`e]0;ignored`e")
[void]$t.Feed("\A`r`nB`r`nC`r`nD")
Assert-Value ($model.Compose($frame)).Visible $false 'hidden cursor'
Assert-Screen @('B','C','D')
[void]$t.Feed("`e[2;3r`e[3;1H`nE")
Assert-Screen @('B','D','E')
[void]$t.Feed("`e[2;1H`eM")
Assert-Screen @('B','','D')
$model.Resize(6, 3)
[void]$t.Feed("`e[?1049l")
Assert-Screen @('hello','! X','')
[void]$t.Feed("`e[H`e[2C`e[P`e[2;2H`e[@")
Assert-Screen @('helo','!  X','')
[void]$t.Feed("`e[2J`e[H界語`e[2Gz`e[3;1H12345界")
Assert-Screen @('','12345','界')
[void]$t.Feed("`e[1;1H界語`e[2Gz")
Assert-Screen @(' z語','12345','界')
$model.Resize(3,3)
Assert-Screen @(' z','123','界')
[void]$t.Feed("`e[3;1H")
$model.Resize(3,1)
Assert-Screen @('界')
[void]$t.Feed("`e[2G`e[K")
Assert-Screen @('')
$model.Resize(1,1)
[void]$t.Feed("a界b`e[?7lxy")
Assert-Screen @('y')
Assert-Value ($t.Key(20,0,0)) "`e[B" 'down'
Assert-Value ($t.Key(31,0,0x1000)) "`u{3}" 'ctrl c'
Assert-Value ($t.Key(29,97,2)) "`ea" 'alt a'
Assert-Value ($t.Key(67,0,0)) "`u{7f}" 'backspace'
Assert-Value ($t.Key(22,0,0x1001)) "`e[1;6C" 'ctrl shift right'
Assert-Value ($t.Key(0,0x1f600,0)) "`u{1f600}" 'non BMP'
Assert-Value ($t.Key(66,10,0)) "`r" 'return'
Assert-Value ($t.Paste('abc')) 'abc' 'paste'
Assert-Value ($t.FocusChanged($false)) '' 'focus opt-in'
[void]$t.Feed("`e[?100")
[void]$t.Feed("4h")
Assert-Value ($t.FocusChanged($false)) "`e[O" 'focus out'
Assert-Value ($t.FocusChanged($true)) "`e[I" 'focus in'
[void]$t.Feed("`e[?1004l")
Assert-Value ($t.FocusChanged($true)) '' 'focus disabled'
[void]$t.Feed("`e[?1;2004h")
Assert-Value ($t.Key(20,0,0)) "`eOB" 'application down'
Assert-Value ($t.Paste("a`e[201~b")) "`e[200~a[201~b`e[201~" 'bracketed paste'
[void]$t.Feed("`e[?1;2004l")
Assert-Value ($t.Key(20,0,0)) "`e[B" 'ordinary down'
Assert-Value ($t.Paste('end')) 'end' 'unbracketed paste'
Write-Host 'Console terminal checks passed.'
