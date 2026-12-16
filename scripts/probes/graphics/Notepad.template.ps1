# Notepad.canvas.ps1. Adapted from Scott Mansfield's Notepad.ps1 menu,
# status and viewport semantics. PowerPad supplies the compiled text engine.
$bytes=[Convert]::FromBase64String('@IMAGE@')
$image=[Reflection.Assembly]::Load($bytes)
$type=$image.GetType('PowerPadDocument',$true)
$lexer=$image.GetType('PowerPadPowerShellLexer',$true)
$folder=[IO.Directory]::CreateDirectory([IO.Path]::Combine($env:PWSH_USER_SCRIPTS,'Notes'))
$s=@{
    Type=$type; Lexer=$lexer; Doc=$type::new(''); Folder=$folder
    Tokens=[Activator]::CreateInstance($lexer.GetMethod('Scan').GetParameters()[2].ParameterType)
    Palette=@{Variable=0xff9cdcfe;String=0xffce9178;Comment=0xff78b66a;Keyword=0xffc586c0;Number=0xffb5cea8;Operator=0xffd4d4d4;Type=0xff4ec9b0;Command=0xffdcdcaa}
    Menus=@('File','Edit','View'); Items=@{
        File=@('New','Open…','Save','Save as…')
        Edit=@('Undo','Redo','Cut','Copy','Paste','Select all')
        View=@('Zoom in','Zoom out','Reset zoom','Line numbers','Status bar','PowerShell colors')
    }
    Menu='';Name='';Zoom=100;Numbers=$true;Status=$true;Syntax=$true;First=0;Left=0;Pos=0;Anchor=0
    Reveal=$true;Message='';Animating=$false;Cache=@{};Page=0;Draft=''
}
$s.Load={
    param($s,$name)
    $text=''
    if ($name) {
        $file=[IO.FileInfo]::new([IO.Path]::Combine($s.Folder.FullName,$name))
        if (!$file.Exists -or $file.LinkTarget -or $file.Length -gt 1048576) { throw 'File unavailable or larger than 1 MB' }
        $text=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true)).Replace("`r`n","`n").Replace("`r","`n")
    }
    $t=$s.Type
    $s.Doc=$t::new($text)
    $s.Name=$name
    $s.Original=$text
    $s.Pos=$s.Anchor=$s.First=$s.Left=0
    $s.Cache=@{}
    $s.Reveal=$true
    $s.Draft=''
}
$s.Action={
    param($s,$cmd,$value)
    $d=$s.Doc
    $s.Menu=''
    $s.Message=''
    $lo=[Math]::Min([int]$s.Pos,[int]$s.Anchor)
    $len=[Math]::Abs($s.Pos-$s.Anchor)
    switch ($cmd) {
        'New' { & $s.Load $s '';return }
        'Open…' {
            $s.Files=@($s.Folder.EnumerateFiles() | Where-Object { !$_.LinkTarget -and $_.Extension -in '.txt','.ps1' } | Sort-Object LastWriteTimeUtc -Descending | ForEach-Object Name)
            if (!$s.Files.Count) { $s.Message='No notes yet';return }
            $s.Page=0;$s.Menu='Open';return
        }
        'Open' { & $s.Load $s $value;return }
        'Save as…' { $s.Menu='Name';$s.Entry='';Show-SoftKeyboard;return }
        'Save' {
            if (!$s.Name -and !$value) { & $s.Action $s 'Save as…';return }
            $name=if ($value) { $value } else { $s.Name }
            if ($name -notmatch '^[\p{L}\p{N}_ -][\p{L}\p{N}_ .-]{0,70}$') { $s.Message='Choose a simple file name';return }
            if ($name -notmatch '\.(ps1|txt)$') { $name+='.txt' }
            $file=[IO.FileInfo]::new([IO.Path]::Combine($s.Folder.FullName,$name))
            if ($file.LinkTarget -or ($file.Exists -and ($value -or [IO.File]::ReadAllText($file.FullName).Replace("`r`n","`n").Replace("`r","`n") -cne $s.Original))) {
                $s.Message='Name in use or changed. Save as a new name.';return
            }
            $text=$d.GetText(0,$d.Length)
            $temp=$file.FullName+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
            [IO.File]::WriteAllText($temp,$text)
            [IO.File]::Move($temp,$file.FullName,(!$value))
            if ($s.Draft) { [IO.File]::Delete($s.Draft);$s.Draft='' }
            $s.Original=$text;$s.Name=$name;$d.MarkSaved();$s.Message='Saved';return
        }
        'Select all' { $s.Anchor=0;$s.Pos=$d.Length;$s.Reveal=$true;return }
        'Copy' { if ($len) { Set-AndroidClipboard -Text ($d.GetText($lo,$len)) };return }
        'Cut' { if (!$len) {return};Set-AndroidClipboard -Text ($d.GetText($lo,$len));$value='' }
        'Paste' { $value=Get-AndroidClipboard;if (!$value) {return} }
        'Zoom in' { $s.Zoom=[Math]::Min(220,$s.Zoom+10);$s.Reveal=$true;return }
        'Zoom out' { $s.Zoom=[Math]::Max(60,$s.Zoom-10);$s.Reveal=$true;return }
        'Reset zoom' { $s.Zoom=100;$s.Reveal=$true;return }
        'Line numbers' { $s.Numbers=!$s.Numbers;return }
        'Status bar' { $s.Status=!$s.Status;return }
        'PowerShell colors' { $s.Syntax=!$s.Syntax;return }
        'Undo' { $next=$d.Undo() }
        'Redo' { $next=$d.Redo() }
        'Replace' {}
        default {return}
    }
    if ($cmd -notin 'Undo','Redo') {
        $value=([string]$value).Replace("`r`n","`n").Replace("`r","`n").Replace("`t",'    ')
        if (!$len -and !$value.Length) {return}
        $d.BeginGroup()
        $d.Replace($lo,$len,$value)
        $next=$lo+$value.Length
    }
    if ($next -lt 0) {return}
    $s.Pos=$s.Anchor=$next
    $s.Reveal=$true;$s.Cache=@{}
    # Closing a Canvas tab is immediate. Preserve unsaved work as a separate note.
    if (!$s.Draft) { $s.Draft=[IO.Path]::Combine($s.Folder.FullName,('Draft-'+[guid]::NewGuid().ToString('N').Substring(0,12)+'.txt')) }
    [IO.File]::WriteAllText($s.Draft+'.tmp',$d.GetText(0,$d.Length))
    [IO.File]::Move($s.Draft+'.tmp',$s.Draft,$true)
}
$s.Draw={
    param($s,$canvas,$w,$h)
    $u=[Math]::Min($w/8.6,$h/7.5)
    if ($u -lt 1) {return}
    $s.Unit=$u
    $font=[float]($u*0.335*$s.Zoom/100)
    $cw=Measure-CanvasText 'M' -Size $font
    $lh=$font*1.45
    $s.Cw=$cw;$s.Lh=$lh
    $d=$s.Doc
    $count=$d.LineCount()
    $line=$d.LineOf($s.Pos)
    $col=$s.Pos-$d.LineStart($line)
    $gutter=if ($s.Numbers) { $cw*([string]$count).Length+0.44*$u } else {0}
    $x0=$gutter+0.28*$u;$s.X=$x0
    $s.Y=1.2*$u
    $rows=[Math]::Max(1,[int][Math]::Floor(($h-$s.Y-0.68*$u*[int]$s.Status)/$lh))
    $cols=[Math]::Max(1,[int][Math]::Floor(($w-$x0-0.18*$u)/$cw))
    $s.Rows=$rows
    if ($s.Reveal) {
        $s.First=[Math]::Clamp([int]$s.First,($line-$rows+1),$line)
        $s.Left=[Math]::Clamp([int]$s.Left,($col-$cols+1),$col)
        $s.Reveal=$false
    }
    $s.First=[Math]::Clamp([int]$s.First,0,[Math]::Max(0,$count-$rows))
    $white=0xfff1f1f1;$muted=0xffa6a6a6;$accent=0xff60cdff
    Add-CanvasRect $canvas 0 0 $w $h 0xff202020
    Add-CanvasRect $canvas 0 0 $w $u 0xff292929
    for ($i=0;$i -lt 3;$i++) {
        $x=$i*1.47*$u
        if ($s.Menu -eq $s.Menus[$i]) { Add-CanvasRoundRect $canvas ($x+4) 5 ($x+1.47*$u-4) ($u-5) (0.1*$u) 0xff424242 }
        Add-CanvasText $canvas $s.Menus[$i] ($x+0.24*$u) (0.61*$u) (0.345*$u) $white
    }
    $title=if (!$s.Name) {'Untitled'} else {$s.Name}
    if ($d.Modified()) { $title='• '+$title }
    if ($title.Length -gt 19) { $title=$title.Substring(0,18)+'…' }
    Add-CanvasText $canvas $title (4.8*$u) (0.59*$u) (0.275*$u) $muted
    $sel=[Math]::Min($s.Anchor,$s.Pos);$endSel=[Math]::Max($s.Anchor,$s.Pos)
    $lex=$s.Lexer
    $mode=0
    for ($i=0;$i -lt [Math]::Min($count,$s.First+$rows);$i++) {
        if (!$s.Syntax -and $i -lt $s.First) {continue}
        $start=$d.LineStart($i)
        $n=$d.LineEnd($i,$count)-$start
        if ($s.Syntax) {
            if (!$s.Cache.ContainsKey($i)) {
                $s.Tokens.Clear()
                $mode=$lex::Scan($d.GetText($start,$n),$mode,$s.Tokens)
                $s.Cache[$i]=@{Mode=$mode;Tokens=$s.Tokens.ToArray()}
            }
            $mode=$s.Cache[$i].Mode
        }
        if ($i -lt $s.First) {continue}
        $y=$s.Y+($i-$s.First)*$lh
        $baseline=$y+$font
        if ($s.Numbers) { Add-CanvasText $canvas ([string]($i+1)) (0.16*$u) $baseline ($font*0.85) $muted }
        $a=$start+$s.Left
        $length=[Math]::Min($cols,$n-$s.Left)
        $from=[Math]::Max($sel,$a);$until=[Math]::Min($endSel,$a+$length)
        if ($until -gt $from) { Add-CanvasRect $canvas ($x0+($from-$a)*$cw) $y ($x0+($until-$a)*$cw) ($y+$lh) 0xff264f78 }
        if ($length -gt 0) {
            $at=$a
            if ($s.Syntax) {
                foreach ($span in $s.Cache[$i].Tokens) {
                    $b=[Math]::Max($a,$start+$span.Start)
                    $e=[Math]::Min($a+$length,$start+$span.Start+$span.Length)
                    $color=$s.Palette[[string]$span.Kind]
                    if (!$color -or $e -le $b) {continue}
                    if ($b -gt $at) { Add-CanvasText $canvas ($d.GetText($at,$b-$at)) ($x0+($at-$a)*$cw) $baseline $font $white }
                    Add-CanvasText $canvas ($d.GetText($b,$e-$b)) ($x0+($b-$a)*$cw) $baseline $font $color
                    $at=$e
                }
            }
            if ($at -lt $a+$length) { Add-CanvasText $canvas ($d.GetText($at,$a+$length-$at)) ($x0+($at-$a)*$cw) $baseline $font $white }
        }
        if ($i -eq $line -and $col -ge $s.Left) {
            $cx=$x0+($col-$s.Left)*$cw
            Add-CanvasRect $canvas $cx $y ($cx+3) ($y+$lh) $accent
        }
    }
    if ($s.Status -or $s.Message) {
        Add-CanvasRect $canvas 0 ($h-0.66*$u) $w $h 0xff292929
        $status=if ($s.Message) {$s.Message} else {"Ln $($line+1), Col $($col+1)    $($d.Length) chars    $($s.Zoom)%    UTF-8"}
        Add-CanvasText $canvas $status (0.2*$u) ($h-0.23*$u) (0.266*$u) $muted
    }
    if (!$s.Menu) {return}
    $s.Mx=[Math]::Max(0,[array]::IndexOf($s.Menus,$s.Menu))*1.47*$u
    $items=$s.Items[$s.Menu]
    if ($s.Menu -eq 'Name') { $items=@("Name: $($s.Entry)│",'Save','Cancel') }
    if ($s.Menu -eq 'Open') {
        $items=@($s.Files | Select-Object -Skip $s.Page -First 5)
        if ($s.Files.Count -gt 5) { $items+='More…' }
    }
    $s.Options=$items
    Add-CanvasRoundRect $canvas $s.Mx $u ($s.Mx+5.6*$u) ((1.08+$items.Count)*$u) (0.12*$u) 0xff383838
    for ($i=0;$i -lt $items.Count;$i++) {
        $label=$items[$i]
        if ($label.Length -gt 26) { $label=$label.Substring(0,25)+'…' }
        Add-CanvasText $canvas $label ($s.Mx+0.24*$u) ((1.64+$i)*$u) (0.31*$u) $white
    }
}
$s.Input={
    param($s,$e,$x,$y)
    try {
        $d=$s.Doc
        $u=$s.Unit
        if ($e.Type -eq 'key') {
            $code=[int]$e.KeyCode
            if ($s.Menu -eq 'Name') {
                if ($code -eq 67 -and $s.Entry) { $s.Entry=$s.Entry.Substring(0,$s.Entry.Length-1) }
                elseif ($code -in 66,160 -and $s.Entry) { & $s.Action $s Save $s.Entry }
                elseif ($code -eq 111) { $s.Menu='' }
                elseif ($e.Unicode -ge 32) { $s.Entry+=[char]::ConvertFromUtf32($e.Unicode) }
                return $true
            }
            if ($e.MetaState -band 4096) {
                $op=@{29='Select all';31='Copy';52='Cut';50='Paste';54='Undo';53='Redo';47='Save';43='Open…';42='New'}[$code]
                if ($op) { & $s.Action $s $op;return $true }
            }
            $s.Menu=''
            $pos=$s.Pos
            if ($code -in 19,20,21,22,122,123) {
                $line=$d.LineOf($pos)
                $col=$pos-$d.LineStart($line)
                if ($code -in 19,20) {
                    $line=[Math]::Clamp(($line+2*$code-39),0,($d.LineCount()-1))
                    $pos=[Math]::Min($d.LineEnd($line,$d.LineCount()),$d.LineStart($line)+$col)
                }
                elseif ($code -eq 122) { $pos=$d.LineStart($line) }
                elseif ($code -eq 123) { $pos=$d.LineEnd($line,$d.LineCount()) }
                else { $pos=[Math]::Clamp(($pos+2*$code-43),0,$d.Length) }
                $s.Pos=$pos;if (!($e.MetaState -band 1)) {$s.Anchor=$pos}
                $s.Reveal=$true;return $true
            }
            if ($code -in 67,112) {
                if ($s.Anchor -eq $pos) {
                    $s.Anchor=if ($code -eq 67) {[Math]::Max(0,$pos-1)} else {[Math]::Min($d.Length,$pos+1)}
                    if ($s.Anchor -gt 0 -and $s.Anchor -lt $d.Length -and [char]::IsLowSurrogate($d.At($s.Anchor))) {
                        if ($code -eq 67) { $s.Anchor-- } else { $s.Anchor++ }
                    }
                }
                & $s.Action $s Replace ''
            }
            elseif ($code -in 66,160) { & $s.Action $s Replace "`n" }
            elseif ($code -eq 61) { & $s.Action $s Replace '    ' }
            elseif ($e.Unicode -ge 32) { & $s.Action $s Replace ([char]::ConvertFromUtf32($e.Unicode)) }
            return $true
        }
        if (!$u) {return $false}
        if ($e.Pointers -gt 1) {
            $dist=[Math]::Sqrt([Math]::Pow($e.X2-$e.X,2)+[Math]::Pow($e.Y2-$e.Y,2))
            if ($e.Action -eq 5) { $s.Distance=$dist;$s.Initial=$s.Zoom }
            if ($e.Action -eq 2 -and $s.Distance) { $s.Zoom=[Math]::Clamp([int]($s.Initial*$dist/$s.Distance),60,220) }
            $s.Press=$false;return $true
        }
        if ($e.Action -eq 0) {
            $s.Press=$false
            if ($y -lt $u) {
                $name=$s.Menus[[int][Math]::Floor($x/(1.47*$u))]
                $s.Menu=if ($name -eq $s.Menu) {''} else {$name}
                return $true
            }
            if ($s.Menu) {
                $i=[int][Math]::Floor($y/$u)-1
                if ($x -lt $s.Mx -or $x -ge $s.Mx+5.6*$u -or $i -lt 0 -or $i -ge $s.Options.Count) { $s.Menu='';return $true }
                $item=$s.Options[$i]
                if ($s.Menu -eq 'Open') {
                    if ($item -eq 'More…') { $s.Page+=5;if ($s.Page -ge $s.Files.Count) {$s.Page=0} }
                    else { & $s.Action $s Open $item }
                }
                elseif ($s.Menu -eq 'Name') {
                    if ($i -eq 1 -and $s.Entry) { & $s.Action $s Save $s.Entry }
                    elseif ($i -eq 2) { $s.Menu='' }
                    else { Show-SoftKeyboard }
                }
                else { & $s.Action $s $item }
                return $true
            }
            $s.Press=$true;$s.StartX=$x;$s.StartY=$y;$s.Scroll=$s.First;$s.Pan=$s.Left;$s.Drag=$false
        }
        if (!$s.Press) {return $false}
        if ($e.Action -eq 3) { $s.Press=$false;return $false }
        if ([Math]::Abs($y-$s.StartY)+[Math]::Abs($x-$s.StartX) -gt 0.15*$u) {
            $s.Drag=$true
            $s.First=$s.Scroll+[int](($s.StartY-$y)/$s.Lh)
            $s.Left=[Math]::Max(0,($s.Pan+[int](($s.StartX-$x)/$s.Cw)))
        }
        if ($e.Action -eq 1) {
            $s.Press=$false
            if (!$s.Drag) {
                $line=[Math]::Clamp(($s.First+[int][Math]::Floor(($y-$s.Y)/$s.Lh)),0,($d.LineCount()-1))
                $s.Pos=$s.Anchor=[Math]::Min($d.LineEnd($line,$d.LineCount()),$d.LineStart($line)+[Math]::Max(0,[int](($x-$s.X)/$s.Cw)))
                $s.Reveal=$true
                Show-SoftKeyboard
            }
        }
        return $true
    }
    catch { $s.Message=$_.Exception.GetBaseException().Message;return $true }
}
@{State=$s;Draw=$s.Draw;Input=$s.Input}
