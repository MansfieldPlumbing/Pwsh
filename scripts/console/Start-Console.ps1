<#
.SYNOPSIS
Starts the Pwsh console: the shipped start script for -Startup ConsoleHost.
.DESCRIPTION
Run by the host from PWSH_APP_SCRIPTS. Draws the console core on the app window
through AndroidCanvas, handles input, then runs the user's Profile.ps1 from the
app's files directory inside the console session. A marker file guards against a
profile that ends the process: if the previous start left it behind, this start
skips the profile and says so. Derived from scripts/probes/console-screen/Profile.ps1;
see docs/console-host.md.
#>
$ErrorActionPreference = 'Stop'
Import-Module ([IO.Path]::Combine($PSScriptRoot, 'AndroidCanvas.psm1'))
if ($InitialWorkspace) { [void][Reflection.Assembly]::Load('Pwsh.Terminal') }
Import-Module ([IO.Path]::Combine($PSScriptRoot, 'Console.psm1'))
Import-Module ([IO.Path]::Combine($PSScriptRoot, 'ConsoleSession.psm1'))
Initialize-AndroidCanvas -NativeActivity $NativeActivityHandle -PscInterop:($null -ne $InitialWorkspace)
$global:TabFont = Get-AndroidSystemTypeface SANS_SERIF
if ($InitialWorkspace) {
    $global:ConsoleTabs = $InitialWorkspace
    Write-AndroidLog "WORKSPACE adopted $($global:ConsoleTabs.GetType().Assembly.GetName().Name)"
}
else { $global:ConsoleTabs = New-ConsoleTabs -Directory ([AppContext]::BaseDirectory) }
$global:GeometryType = $global:ConsoleTabs.GetType()
$global:NativeDistance = $global:NativePinch = $null
if ($InitialWorkspace -and [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -eq 'Arm64') {
    $global:NativeDistance = Get-NativeExport 'libpwsh-geometry.so' 'DistanceSquared' ([double]) @([double],[double],[double],[double])
    $global:NativePinch = Get-NativeExport 'libpwsh-geometry.so' 'PinchSize' ([double]) @([double],[double],[double])
    foreach ($v in -2.5,0.0,1.0,13.25,1080.0) {
        if ($global:NativeDistance.Invoke($v,2.0,3.5,-1.0) -ne $global:GeometryType::DistanceSquared($v,2.0,3.5,-1.0) -or
            $global:NativePinch.Invoke(12.0,$v,3.0) -ne $global:GeometryType::PinchSize(12.0,$v,3.0)) {
            throw 'PSC AArch64 workspace geometry mismatch'
        }
    }
    Write-AndroidLog 'WORKSPACE PSC AArch64 geometry matched 10 managed results'
}
$nativeError = $null
$nativeModule = [IO.Path]::Combine($PSScriptRoot, 'ConsoleNative.psm1')
$sessionOptions = @{}
if ([IO.File]::Exists($nativeModule)) {
    try {
        $sessionOptions.NativeBindings = Get-AndroidProcessBindings
        $sessionOptions.NativeModulePath = $nativeModule
        Import-Module $nativeModule -ArgumentList (,$sessionOptions.NativeBindings)
        $global:WorkspaceTools = @(
            foreach ($path in [IO.Directory]::EnumerateFiles($sessionOptions.NativeBindings.Directory,'libpwsh-tool-*.so')) {
                if ([IO.Path]::GetFileName($path) -cmatch '^libpwsh-tool-([a-z0-9][a-z0-9-]{0,47})\.so$') { $Matches[1] }
            }
        )
    }
    catch { $nativeError = $_.Exception.Message; $sessionOptions = @{} }
}
$global:ConsoleOptions = $sessionOptions
Import-Module ([IO.Path]::Combine($PSScriptRoot,'WorkspaceProfiles.psm1'))
$files = [IO.Path]::TrimEndingDirectorySeparator([AppContext]::BaseDirectory)
$global:WorkspaceScript = [IO.FileInfo]::new([IO.Path]::Combine($PSScriptRoot,'Workspace.ps1'))
$legacy = [IO.Path]::Combine($files,'Profile.ps1')
foreach ($f in [IO.Directory]::GetFiles($files)) {
    if ([IO.Path]::GetFileName($f) -eq 'Profile.ps1') { $legacy=$f; break }
}
$global:Profiles=Get-WorkspaceProfiles $env:PWSH_USER_SCRIPTS $legacy $global:WorkspaceTools
$global:PROFILE=$global:Profiles.Shells['PowerShell'].Path
function global:Open-ConsoleTab([string]$Id) {
    if (!$Id) { $Id=$global:Profiles.Default }
    $profileEntry=$global:Profiles.Shells[$Id]
    if (!$profileEntry) { throw 'Unavailable profile' }
    if ($profileEntry.Tool) {
        Add-TerminalTab $global:ConsoleTabs $profileEntry.Tool
        Start-LooperTimer -Name Terminal -Milliseconds 25
        return
    }
    $path=$profileEntry.Path
    Add-ConsoleTab $global:ConsoleTabs $global:ConsoleOptions $path
    $tab=$global:ConsoleTabs.Active
    $tab.ProfileId=$Id
    if ($Id -ne 'PowerShell') { $tab.Caption=$profileEntry.Name }
    $tab.Model.Write('Output', "PowerShell $($PSVersionTable.PSVersion) on Android`n")
    $dir=[IO.Path]::GetDirectoryName($path)
    $marker=[IO.Path]::Combine($dir,'.profile-running')
    if ([IO.FileInfo]::new($path).LinkTarget -or [IO.DirectoryInfo]::new($dir).LinkTarget) {
        $tab.Model.Write('Warning',"Skipped linked profile.`n")
        return
    }
    if ([IO.File]::Exists($marker)) {
        foreach ($other in $global:ConsoleTabs.Items) {
            if ($other.ProfileMarker -eq $marker) { $marker=$null;break }
        }
        if ($marker) {
            [IO.File]::Delete($marker)
            $tab.Model.Write('Warning',"Previous profile startup was interrupted. Skipped this time. Run: . `$PROFILE`n")
            return
        }
    }
    if ([IO.File]::Exists($path)) {
        try {
            if ($marker) { [IO.File]::WriteAllText($marker,'') }
            Start-ConsoleSubmission $tab.Session -ProfilePath $path -Width $tab.Model.GetCols()
            $tab.ProfileMarker=$marker
            $tab.Model.SetPrompt('Running profile> ')
            Start-LooperTimer -Name Command -Milliseconds 40
        }
        catch {
            if ($marker) { [IO.File]::Delete($marker) }
            $tab.Model.Write('Error',"$($_.Exception.Message)`n")
        }
    }
}

function global:Update-TabFocus($Previous,$Current) {
    if ($Previous -eq $Current) { return }
    if ($Previous.App) { $Previous.App.Since=0; Stop-LooperTimer -Name Canvas }
    if ($Previous.App.Pixel) {
        $Previous.App.Pixel.Pointer.Invoke(3,-1,0,0,0)
        $Previous.App.State.Down=$false
        $Previous.App.Pixel.Last=0
    }
    foreach ($view in $Previous,$Current) {
        if (!$view.Pty -or !$view.Busy()) { continue }
        $sequence = $view.Model.Terminal.FocusChanged($view -eq $Current)
        if ($sequence) {
            try { Send-PwshPty $view.Pty $sequence }
            catch { Write-AndroidLog 'Terminal focus delivery failed' }
        }
    }
}

function global:Switch-ConsoleTab([int] $Action, [IO.FileInfo] $Script, [string] $Tool, $Target, [int] $Gap) {
    $global:SettingsPress = -1
    $global:ConsoleTabs.Settings.Category=0
    $global:SettingsViewport=$null
    $previous = $global:ConsoleTabs.Active
    $global:TabPress = $null
    if ($global:EditorTab) { Hide-WorkspaceKeyboard }
    $global:AppMenu = $null
    Stop-LooperTimer
    $global:G.Mode = 'done'
    $global:G.LastTapTicks = 0L
    try {
        switch ($Action) {
            0 { Open-ConsoleTab $Tool }
            5 {
                Add-ConsoleTab $global:ConsoleTabs $global:ConsoleOptions $global:PROFILE -Script $Script
                Start-LooperTimer -Name Command -Milliseconds 40
            }
            2 { [void]$global:ConsoleTabs.Close() }
            4 {
                $global:ConsoleTabs.OpenSettings()
                Hide-WorkspaceKeyboard
                $global:ConsoleKeyboard = $false
            }
            3 {
                if ($global:ConsoleTabs.Active.Pty) {
                    $global:ConsoleTabs.Active.Close()
                    $global:ConsoleTabs.Active.Caption += ' [stopped]'
                }
                else { Stop-ConsoleSubmission $global:ConsoleTabs.Active.Session }
            }
            6 {
                Add-TerminalTab $global:ConsoleTabs $Tool
                Start-LooperTimer -Name Terminal -Milliseconds 25
            }
            9 { Open-PixelTab $global:ConsoleTabs }
            7 { $global:ConsoleTabs.Select($Target) }
            8 { [void]$global:ConsoleTabs.MoveTab($Target.Id,$Gap) }
            default { $global:ConsoleTabs.Cycle($Action) }
        }
    }
    catch {
        if ($global:ConsoleTabs.Active -eq $global:ConsoleTabs.Settings) { $global:ConsoleTabs.Settings.Warning = 'Could not open session' }
        elseif ($global:ConsoleTabs.Active.App) { $global:ConsoleTabs.Active.Failure = $_.Exception.Message }
        else { $global:ConsoleTabs.Active.Model.Write('Error', "$($_.Exception.Message)`n") }
    }
    Update-TabFocus $previous $global:ConsoleTabs.Active
    $global:ConsoleAtWall = $false
    Request-WindowDraw
}
function global:ConvertTo-CanvasColor([int] $Rgb) {
    ConvertTo-ArgbColor (($Rgb -shr 16) -band 0xff) (($Rgb -shr 8) -band 0xff) ($Rgb -band 0xff)
}

function global:Show-WorkspaceSettings($Canvas, [float] $Left, [float] $Top, [float] $Width, [float] $Height, [float] $Button) {
    $p = $global:ConsoleTabs.Settings
    $font = $global:TabFont
    $cards = $p.Cards
    $wide = $Width -ge 12*$Button
    $u = [Math]::Min([double]$Button,$Width/9.55)
    $clipTop = $Top+1.12*$u
    $clipEnd = $Top+$Height
    $v=$global:SettingsViewport
    if (!$v) { $v=@{Offset=0.0};$global:SettingsViewport=$v }
    $v.Top=$clipTop; $v.End=$clipEnd; $v.Unit=$u
    $v.Anchors=@()
    $extent=0.0
    for ($group=0;$group -lt $p.Pages.Length;$group++) {
        $v.Anchors+=$extent
        $extent+=$u*(1.20+1.42*@($cards | Where-Object Page -eq $group).Count)
        if (!$group) { $extent+=1.65*$u }
        if ($group -eq 3) { $extent+=(3.7+$options.Count)*$u }
    }
    $v.Limit=[Math]::Max(0.0,$extent+0.6*$u-($clipEnd-$clipTop))
    $v.Offset=[Math]::Clamp([double]$v.Offset,0.0,$v.Limit)
    $v.Commands=[Collections.Generic.List[int]]::new()
    $v.Choices=@{}
    $options=@()
    if ($v.Expanded) {
        $options=switch ($v.Expanded) {
            30 { $global:Profiles.Shells.Keys }
            31 { 'Defaults';$global:Profiles.Shells.Keys }
            32 { 'Inherit';$global:Profiles.Schemes.Keys }
            33 { 'Inherit';$global:Profiles.Syntax.Keys }
        }
        $options=@($options)
    }
    $v.Rect=@{}
    $body=$false
    $widthUsed = [Math]::Min([double]$Width,17.5*$u)
    $x = $Left+($Width-$widthUsed)/2+0.26*$u
    $right = $x+$widthUsed-0.52*$u
    $hits = [Collections.Generic.List[object]]::new()
    $fg=$p.LabelColor; $hint=$p.HintColor; $accent=$p.AccentColor
    $addHit = {
        param($a,$b,$r,$bottom,$cmd)
        if ($body) {
            $v.Commands.Add($cmd)
            $v.Rect[$cmd]=@($b,$bottom)
            $b=[Math]::Max($clipTop,[double]$b)
            $bottom=[Math]::Min($clipEnd,[double]$bottom)
            if ($bottom -le $b) { return }
        }
        $hits.Add(@{X=$a;Y=$b;R=$r;B=$bottom;Command=$cmd})
        if ($p.FocusCommand -eq $cmd) {
            Add-CanvasRect $Canvas $a ($bottom-0.04*$u) $r $bottom $accent
        }
    }
    Add-CanvasText $Canvas '←' ($x+0.1*$u) ($Top+0.75*$u) (0.5*$u) $fg -Typeface $font
    & $addHit $x $Top ($x+$u) ($Top+$u) 10
    Add-CanvasText $Canvas 'Settings' ($x+1.02*$u) ($Top+0.76*$u) (0.51*$u) $fg -Typeface $font
    $navWidth = if ($wide) { 4*$u } else { 1.06*$u }
    $icons=@('◐','⌨','▤','◎')
    Add-CanvasRect $Canvas ($x-0.2*$u) $clipTop ($x+$navWidth) $clipEnd 0xff292929
    $y=$Top+1.12*$u
    for ($i=0;$i -lt $p.Pages.Length;$i++) {
        $nx=$x
        $ny=$y+$i*$u
        $nr=$nx+$navWidth-0.05*$u
        if ($p.Category -eq $i) {
            Add-CanvasRoundRect $Canvas $nx $ny $nr ($ny+0.9*$u) (0.12*$u) 0xff393939
            Add-CanvasRoundRect $Canvas $nx ($ny+0.22*$u) ($nx+0.065*$u) ($ny+0.68*$u) (0.032*$u) $accent
        }
        Add-CanvasText $Canvas $icons[$i] ($nx+0.26*$u) ($ny+0.61*$u) (0.42*$u) $fg -Typeface $font
        if ($wide) { Add-CanvasText $Canvas $p.Pages[$i] ($nx+1.05*$u) ($ny+0.56*$u) (0.315*$u) $fg -Typeface $font }
        & $addHit $nx $ny $nr ($ny+0.9*$u) (100+$i)
    }
    $x+=$navWidth+0.25*$u
    $v.Rail=$x
    $body=$true
    $saved=Save-CanvasState $Canvas
    try {
    $null=Set-CanvasClip $Canvas $x $clipTop $right $clipEnd
    $y=$clipTop-$v.Offset
    for ($group=0;$group -lt $p.Pages.Length;$group++) {
    Add-CanvasText $Canvas $p.Pages[$group] $x ($y+0.77*$u) (0.5*$u) $fg -Typeface $font
    $y+=1.2*$u
    if ($group -eq 0) {
        Add-CanvasRoundRect $Canvas $x $y $right ($y+1.46*$u) (0.14*$u) 0xff0c0c0c
        $sz=[float]($u*0.32*$p.Zoom/100)
        $color=if ($p.Highlight) { 0xfff9f1a5 } else { $fg }
        $base=$y+0.83*$u
        Add-CanvasText $Canvas 'PS> ' ($x+0.28*$u) $base $sz $fg
        Add-CanvasText $Canvas 'Get-Date' ($x+0.28*$u+2.4*$sz) $base $sz $color
        $cx=$x+0.32*$u+7.2*$sz
        Add-CanvasRect $Canvas $cx ($base-0.82*$sz) ($cx+0.045*$u) ($base+0.14*$sz) $accent
        $y+=1.65*$u
    }
    foreach ($card in $cards) {
        if ($card.Page -ne $group) { continue }
        $bottom=$y+1.32*$u
        Add-CanvasRoundRect $Canvas $x $y $right $bottom (0.13*$u) $p.CardColor
        Add-CanvasText $Canvas $card.Title ($x+0.28*$u) ($y+0.56*$u) (0.344*$u) $fg -Typeface $font
        Add-CanvasText $Canvas $card.Subtitle ($x+0.28*$u) ($y+0.99*$u) (0.258*$u) $hint -Typeface $font
        switch ($card.Kind) {
            'Zoom' {
                $labels=@('−',"$($p.Zoom)%",'+')
                for ($i=0;$i -lt 3;$i++) {
                    $a=$right-(3-$i)*1.04*$u-0.11*$u
                    Add-CanvasRoundRect $Canvas $a ($y+0.23*$u) ($a+0.98*$u) ($bottom-0.23*$u) (0.09*$u) 0xff424242
                    $size=if ($i -eq 1) {0.28*$u} else {0.41*$u}
                    $offset=if ($i -eq 1) {0.16*$u} else {0.35*$u}
                    Add-CanvasText $Canvas $labels[$i] ($a+$offset) ($y+0.77*$u) $size $fg -Typeface $font
                    & $addHit $a $y ($a+1.04*$u) $bottom (5+$i)
                }
            }
            'Palette' {
                for ($i=0;$i -lt $p.Accents.Length;$i++) {
                    $a=$right-($p.Accents.Length-$i)*0.87*$u-0.08*$u
                    $cx=$a+0.435*$u
                    Add-CanvasCircle $Canvas $cx ($y+0.66*$u) (0.29*$u) $p.Accents[$i]
                    if ($i -eq $p.ColorIndex) { Add-CanvasCircle $Canvas $cx ($y+0.66*$u) (0.12*$u) $p.PageColor }
                    & $addHit $a $y ($a+0.87*$u) $bottom (20+$i)
                }
            }
            'Choice' {
                $id=$card.Command
                $key=@('Default','Edit','Schemes','Syntax')[$id-30]
                $state=$global:Profiles
                $label=if ($id -lt 32) { $state[$key] } else { Get-ProfileChoice $state $state.Edit $key }
                $label=$label -replace '^pty/',''
                $a=$right-3.91*$u
                Add-CanvasRoundRect $Canvas $a ($y+0.22*$u) ($right-0.15*$u) ($bottom-0.22*$u) (0.11*$u) 0xff424242
                $fs=[Math]::Min(0.29,5.3/[Math]::Max(1,$label.Length))*$u
                Add-CanvasText $Canvas $label ($a+0.14*$u) ($y+0.76*$u) $fs $fg -Typeface $font
                Add-CanvasText $Canvas '⌄' ($right-0.6*$u) ($y+0.73*$u) (0.31*$u) $hint -Typeface $font
                & $addHit $x $y $right $bottom $id
            }
            'Toggle' {
                $id=$card.Command
                $cx=if ($p.Enabled($id)) { $right-0.53*$u } else { $right-1.01*$u }
                Add-CanvasRoundRect $Canvas ($right-1.26*$u) ($y+0.41*$u) ($right-0.28*$u) ($y+0.91*$u) (0.25*$u) ($p.Track($id))
                Add-CanvasCircle $Canvas $cx ($y+0.66*$u) (0.168*$u) ($p.Thumb($id))
                & $addHit $x $y $right $bottom $id
            }
        }
        $y+=1.42*$u
        if ($v.Expanded -eq $card.Command) {
            for ($k=0;$k -lt $options.Count;$k++) {
                $op=200+$k
                $v.Choices[$op]=@{Key=$key;Value=$options[$k]}
                $display=$options[$k] -replace '^pty/',''
                if ($display -eq 'Inherit' -and $state.Edit -eq 'Defaults') { $display='Reset to built-in' }
                Add-CanvasRect $Canvas $x $y $right ($y+0.97*$u) 0xff393939
                Add-CanvasText $Canvas $display ($x+0.36*$u) ($y+0.62*$u) (0.31*$u) $fg -Typeface $font
                & $addHit $x $y $right ($y+$u) $op
                $y+=$u
            }
        }
    }
    if ($group -eq 3) {
        $scheme=$state.Schemes[(Get-ProfileChoice $state $state.Edit Schemes)]
        $syntax=$state.Syntax[(Get-ProfileChoice $state $state.Edit Syntax)]
        Add-CanvasRoundRect $Canvas $x $y $right ($y+3.5*$u) (0.12*$u) (0xff000000 -bor $scheme[1])
        Add-CanvasText $Canvas 'PS>' ($x+0.3*$u) ($y+0.7*$u) (0.35*$u) (0xff000000 -bor $scheme[0])
        Add-CanvasText $Canvas 'return' ($x+1.18*$u) ($y+0.7*$u) (0.35*$u) (0xff000000 -bor $syntax[5])
        Add-CanvasText $Canvas '42' ($x+2.7*$u) ($y+0.7*$u) (0.35*$u) (0xff000000 -bor $syntax[3])
        Add-CanvasText $Canvas '# PowerShell' ($x+3.4*$u) ($y+0.7*$u) (0.35*$u) (0xff000000 -bor $syntax[0])
        $sw=($right-$x-0.6*$u)/8
        for ($k=0;$k -lt 16;$k++) {
            $a=$x+0.3*$u+($k%8)*$sw
            $b=$y+(1.1+0.71*[int]($k -ge 8))*$u
            Add-CanvasRect $Canvas $a $b ($a+$sw-2) ($b+0.66*$u) (0xff000000 -bor $scheme[$k+4])
        }
        $y+=3.7*$u
    }
    }
    if ($p.Warning) { Add-CanvasText $Canvas $p.Warning $x ($y+0.3*$u) (0.25*$u) $hint -Typeface $font }
    }
    finally { Restore-CanvasState $Canvas $saved }
    if ($v.Limit -gt 0) {
        $track=$clipEnd-$clipTop
        $thumb=$track*$track/($track+$v.Limit)
        $y=$clipTop+($track-$thumb)*$v.Offset/$v.Limit
        Add-CanvasRoundRect $Canvas ($right+0.08*$u) $y ($right+0.16*$u) ($y+$thumb) (0.04*$u) 0xff898989
    }
    $global:SettingsLayout=$hits
}

function global:Move-SettingsViewport([double]$Delta) {
    $v=$global:SettingsViewport
    $next=[Math]::Clamp([double]($v.Offset+$Delta),0.0,$v.Limit)
    if ($next -eq $v.Offset) { $v.Speed=0.0;return }
    $v.Offset=$next
    $prefs=$global:ConsoleTabs.Settings
    $prefs.FocusCommand=-1
    $prefs.Category=0
    for ($i=1;$i -lt $v.Anchors.Count;$i++) {
        if ($next+0.1*$v.Unit -ge $v.Anchors[$i] -or $next -eq $v.Limit) { $prefs.Category=$i }
    }
    Request-WindowDraw
}

function global:Get-SettingsHit([float] $X,[float] $Y) {
    foreach ($hit in $global:SettingsLayout) {
        if ($X -ge $hit.X -and $X -lt $hit.R -and $Y -ge $hit.Y -and $Y -lt $hit.B) { return $hit.Command }
    }
    return -1
}

function global:Invoke-SettingsAction([int] $Command) {
    $prefs = $global:ConsoleTabs.Settings
    $global:SettingsPress = -1
    $v=$global:SettingsViewport
    if ($Command -eq 10) { Switch-ConsoleTab 2; return }
    if ($Command -in 30..33) {
        $v.Expanded=if ($v.Expanded -eq $Command) {0} else {$Command}
        $v.Offset=$v.Anchors[3]+1.42*$v.Unit*($Command-30)
    }
    elseif ($Command -ge 200 -and $v.Choices.ContainsKey($Command)) {
        $choice=$v.Choices[$Command]
        try { Set-ProfileChoice $global:Profiles $choice.Key $choice.Value; $prefs.Warning='' }
        catch { $prefs.Warning='Could not save profile' }
        $prefs.FocusCommand=$v.Expanded
        $v.Expanded=0
        $v.Offset=$v.Anchors[3]
    }
    if ($Command -ge 100 -and $Command -lt 100+$prefs.Pages.Length) {
        $v.Expanded=0
        $prefs.Category = $Command-100
        $v=$global:SettingsViewport
        $v.Offset=[Math]::Min([double]$v.Anchors[$prefs.Category],$v.Limit)
        $prefs.FocusCommand = -1
        $global:SettingsLayout = $null
    }
    elseif ($Command -in 1..7 -or $Command -in 11..13 -or $Command -in 20..23) {
        $prefs.Change($Command)
        if ($Command -in 5..7) { $global:ConsoleTextSize = $null }
    }
    Request-WindowDraw
}

function global:Open-AppMenu {
    Stop-LooperTimer
    $global:G.Mode='done'
    $global:G.LastTapTicks=0L
    $tabs=$global:ConsoleTabs
    # PowerPadMenuRow and Paint-MenuRows. Keep the target with the action,
    # independent of sort order, pagination and the displayed caption.
    $new=[Collections.Generic.List[object]]::new()
    $number=0
    foreach ($id in $global:Profiles.Shells.Keys) {
        $number++
        $shortcut=if ($number -le 9) { "Ctrl+Shift+$number" } else { '' }
        $new.Add(@{Text=$global:Profiles.Shells[$id].Name;Action=0;Data=$id;Shortcut=$shortcut;Checked=($id -eq $global:Profiles.Default)})
    }
    $new.Add(@{Text='Settings';Action=4;Shortcut='Ctrl+,'})
    $new.Add(@{Text='Workspace';Action=5;Data=$global:WorkspaceScript;Shortcut='Script'})
    if ($tabs.Pixel) { $new.Add(@{Text=$tabs.Pixel.Labels.Invoke()[0];Action=9;Shortcut='App'}) }
    foreach ($file in ($tabs.Apps($env:PWSH_USER_SCRIPTS) | Sort-Object Name)) {
        $canvas=$file.Name.EndsWith('.canvas.ps1',[StringComparison]::Ordinal)
        $caption=if ($canvas) { $file.Name.Substring(0,$file.Name.Length-11) } else { $file.BaseName }
        $kind=if ($canvas) { 'App' } else { 'Script' }
        $new.Add(@{Text=$caption;Action=5;Data=$file;Shortcut=$kind})
    }
    $open=[Collections.Generic.List[object]]::new()
    foreach ($tab in $tabs.Items) {
        $open.Add(@{Text=$tab.Caption;Action=7;Data=$tab;Checked=($tab -eq $tabs.Active)})
    }
    $global:AppMenu=@{New=$new;Open=$open;Section=0;First=0;Focus=-1;Press=-2}
    Request-WindowDraw
}

function global:Show-AppMenu($Canvas) {
    $m=$global:AppMenu
    if (!$m) { return }
    $layout=$global:ConsoleLayout
    $prefs=$global:ConsoleTabs.Settings
    $u=[Math]::Min([double]$layout.Unit,$layout.Height/5.5)
    $r=$layout.Left+$layout.Width-0.12*$u
    $x=[Math]::Max($layout.Left+0.12*$u,$r-6.9*$u)
    $y=$layout.Top+0.08*$u
    $items=$m.New
    if ($m.Section) { $items=$m.Open }
    $capacity=[int][Math]::Floor($layout.Height/$u-1.35)
    $paged=$items.Count -gt $capacity
    if ($paged) { $capacity-- }
    $m.Capacity=$capacity
    if ($m.Focus -ge 0) { $m.First=$m.Focus-($m.Focus%$capacity) }
    $count=[Math]::Min($capacity,$items.Count-$m.First)
    $m.Left=$x;$m.Right=$r;$m.Top=$y;$m.Unit=$u;$m.Count=$count;$m.Paged=$paged
    $bottom=$y+(1.16+$count+[int]$paged)*$u
    Add-CanvasRoundRect $Canvas $x $y $r $bottom (0.17*$u) 0xff505050
    Add-CanvasRoundRect $Canvas ($x+2) ($y+2) ($r-2) ($bottom-2) (0.17*$u) 0xff292929
    $font=$global:TabFont
    for ($i=0;$i -lt 2;$i++) {
        $a=$x+$i*($r-$x)/2
        $title=if ($i) { "Open tabs ($($m.Open.Count))" } else { 'New tab' }
        Add-CanvasText $Canvas $title ($a+0.29*$u) ($y+0.63*$u) (0.34*$u) $prefs.LabelColor -Typeface $font
        if ($i -eq $m.Section) {
            Add-CanvasRoundRect $Canvas ($a+0.26*$u) ($y+0.91*$u) ($a+($r-$x)/2-0.26*$u) ($y+0.97*$u) (0.03*$u) $prefs.AccentColor
        }
    }
    for ($i=0;$i -lt $count+[int]$paged;$i++) {
        $row=if ($i -eq $count) { @{Text='More…';Shortcut='›'} } else { $items[$m.First+$i] }
        $top=$y+($i+1)*$u
        $hint=$row.Shortcut
        if ($row.Action -eq 7) {
            $hint=if ($row.Checked) {'Current'} elseif ($row.Data.Busy()) {'Running'} elseif ($prefs.Indicators -and $row.Data.Attention) {'Done'} else {''}
        }
        if ($row.Checked -or $i+$m.First -eq $m.Focus -or $m.Press -eq $i) {
            Add-CanvasRoundRect $Canvas ($x+0.09*$u) ($top+0.05*$u) ($r-0.09*$u) ($top+0.97*$u) (0.11*$u) 0xff414141
        }
        if ($row.Checked) {
            Add-CanvasRoundRect $Canvas ($x+0.1*$u) ($top+0.27*$u) ($x+0.17*$u) ($top+0.76*$u) (0.035*$u) $prefs.AccentColor
        }
        $end=$r-0.3*$u
        if ($hint) {
            $end-=Measure-CanvasText $hint -Size (0.263*$u) -Typeface $font
            Add-CanvasText $Canvas $hint $end ($top+0.61*$u) (0.263*$u) $prefs.HintColor -Typeface $font
        }
        $size=0.334*$u
        $advance=Measure-CanvasText $row.Text -Size $size -Typeface $font
        if ($advance -gt $end-$x-0.6*$u) { $size*=($end-$x-0.6*$u)/$advance }
        Add-CanvasText $Canvas $row.Text ($x+0.32*$u) ($top+0.63*$u) $size $prefs.LabelColor -Typeface $font
    }
}

function global:Invoke-AppMenuInput($Event) {
    $m=$global:AppMenu
    if (!$m.Unit) { return $true }
    $items=$m.New
    if ($m.Section) { $items=$m.Open }
    $index=-1
    if ($Event.Type -eq 'key') {
        if ($Event.KeyCode -in 3,24,25,26,164) { return $false }
        if ($Event.Action -ne 0) { return $true }
        switch ($Event.KeyCode) {
            { $_ -in 4,111 } { $global:AppMenu=$null }
            { $_ -in 21,22,61 } { $m.Section=1-$m.Section;$m.Focus=-1;$m.First=0 }
            { $_ -in 19,20 } {
                $i=if ($_ -eq 19) { [Math]::Max(0,$m.Focus)-1 } else { $m.Focus+1 }
                $m.Focus=($i+$items.Count)%$items.Count
            }
            { $_ -in 23,66,160 } { $index=$m.Focus }
        }
    }
    else {
        $slot=[int][Math]::Floor(($Event.Y-$m.Top)/$m.Unit)-1
        if ($Event.X -lt $m.Left -or $Event.X -ge $m.Right -or $slot -lt -1 -or $slot -ge $m.Count+[int]$m.Paged) { $slot=-3 }
        elseif ($slot -eq -1 -and $Event.X -ge ($m.Left+$m.Right)/2) { $slot=-4 }
        if ($Event.Action -eq 3 -or $Event.Pointers -gt 1) { $m.Press=-2 }
        elseif ($Event.Action -eq 0) { $m.Press=$slot }
        elseif ($Event.Action -eq 1) {
            $press=$m.Press;$m.Press=-2
            if ($press -eq $slot) {
                if ($slot -eq -3) { $global:AppMenu=$null }
                elseif ($slot -lt 0) { $m.Section=[int]($slot -eq -4);$m.First=0;$m.Focus=-1 }
                elseif ($slot -eq $m.Count) { $m.First=($m.First+$m.Count)%$items.Count;$m.Focus=-1 }
                else { $index=$m.First+$slot }
            }
        }
        else { return $true }
    }
    if ($index -ge 0 -and $index -lt $items.Count) {
        $entry=$items[$index]
        switch ($entry.Action) {
            0 { Switch-ConsoleTab 0 -Tool $entry.Data }
            5 { Switch-ConsoleTab 5 -Script $entry.Data }
            6 { Switch-ConsoleTab 6 -Tool $entry.Data }
            7 { Switch-ConsoleTab 7 -Target $entry.Data }
            default { Switch-ConsoleTab $entry.Action }
        }
    }
    else { Request-WindowDraw }
    return $true
}

Register-WindowDrawHandler {
    param($Canvas)
    $drawStart = [Diagnostics.Stopwatch]::GetTimestamp()
    $size = Get-CanvasSize $Canvas
    $inset = Get-SystemBarInsets -Keyboard
    $global:KeyboardInset = $inset.Bottom
    $tabs = $global:ConsoleTabs
    if (!$tabs.Layout($size.Width,$size.Height,$inset.Left,$inset.Top,$inset.Right,$inset.Bottom)) { return }
    $areaW = $tabs.ContentWidth; $areaH = $tabs.ContentHeight
    $bar = $tabs.BarHeight
    $gridTop = $tabs.ContentTop
    $settingsOpen = $tabs.Active -eq $tabs.Settings
    $id=$tabs.Active.ProfileId
    $scheme=$global:Profiles.Schemes[(Get-ProfileChoice $global:Profiles $id Schemes)]
    $syntax=$global:Profiles.Syntax[(Get-ProfileChoice $global:Profiles $id Syntax)]
    $background = if ($settingsOpen) { 0x202020 } elseif ($id) { $scheme[1] } else { 0x0c0c0c }
    Clear-Canvas $Canvas -Color (ConvertTo-CanvasColor $background)
    $gear = $tabs.MenuWidth
    $gearLeft = $inset.Left+$areaW-$gear
    $b = $tabs.Button
    $top = $inset.Top + 0.12*$bar
    $base = $top + 0.55*$bar
    $fg = ConvertTo-CanvasColor 0xf5f5f5
    $muted = ConvertTo-CanvasColor 0xbdbdbd
    $accent = $tabs.Settings.AccentColor
    $global:ConsoleBar = @{ Top = $inset.Top; Gear = $gearLeft; Tab = $tabs.Active; Busy = $tabs.Active.Busy() }
    Add-CanvasRect $Canvas $inset.Left $inset.Top ($inset.Left + $areaW) $gridTop -Color (ConvertTo-CanvasColor 0x202020)
    for ($i = 0; $i -lt $tabs.Visible; $i++) {
        $tab = $tabs.Items[$tabs.First+$i]
        $selected = $tab -eq $tabs.Active
        $x = $inset.Left + $tabs.Start + $i*$tabs.Width
        $end = $x + $tabs.Width
        $bg = if ($selected) { ConvertTo-CanvasColor 0x303030 } else { ConvertTo-CanvasColor 0x191919 }
        $color = if ($selected) { $fg } else { $muted }
        $bottom = if ($selected) { $gridTop } else { $gridTop-0.05*$bar }
        Add-CanvasRoundRect $Canvas ($x+5) $top ($end-5) $bottom (0.15*$b) -Color $bg
        Add-CanvasRect $Canvas ($x+5) ($bottom-0.2*$bar) ($end-5) $bottom -Color $bg
        if ($selected) {
            Add-CanvasRoundRect $Canvas ($x+0.24*$b) ($bottom-0.05*$b) ($end-0.24*$b) $bottom (0.025*$b) -Color $accent
        }
        $action = $selected -and ($tabs.CanClose() -or $tab.Busy())
        $labelWidth = $tabs.Width - 0.42*$b
        if ($action) { $labelWidth -= $b }
        if ($tabs.Settings.Indicators -and $tab.Attention) {
            $labelWidth -= 0.32*$b
            Add-CanvasCircle $Canvas ($end-0.26*$b) ($top+0.44*$bar) (0.085*$b) -Color $accent
        }
        $title = $tab.Caption
        if ($tab.Busy() -and !$selected) { $title = "• $title" }
        $fontSize = [float](0.29*$b)
        $advance = Measure-CanvasText $title -Size $fontSize -Typeface $global:TabFont
        if ($advance -gt $labelWidth) { $fontSize *= $labelWidth / $advance }
        Add-CanvasText $Canvas $title -X ($x+0.21*$b) -Y $base -Size $fontSize -Color $color -Typeface $global:TabFont
        if ($action) {
            if ($tab.Busy()) {
                Add-CanvasRoundRect $Canvas ($end-0.62*$b) ($top+0.32*$bar) ($end-0.38*$b) ($top+0.56*$bar) (0.04*$b) -Color $accent
            }
            else { Add-CanvasText $Canvas '×' -X ($end-0.63*$b) -Y ($base+0.04*$b) -Size (0.44*$b) -Color $fg -Typeface $global:TabFont }
        }
    }
    $press = $global:TabPress
    if ($press.Drag -and $press.Gap -ge $tabs.First -and $press.Gap -le $tabs.First+$tabs.Visible) {
        $line = $inset.Left+$tabs.Start+($press.Gap-$tabs.First)*$tabs.Width
        Add-CanvasRoundRect $Canvas ($line-0.018*$b) $top ($line+0.018*$b) $gridTop (0.018*$b) -Color $accent
    }
    $right = $inset.Left + $tabs.Start + $tabs.Visible*$tabs.Width
    if ($tabs.Start) {
        if ($tabs.Settings.Indicators -and $tabs.HasAttention(0,$tabs.First)) {
            Add-CanvasCircle $Canvas ($inset.Left+0.74*$b) ($top+0.22*$bar) (0.07*$b) -Color $accent
        }
        if ($tabs.Settings.Indicators -and $tabs.HasAttention(($tabs.First+$tabs.Visible),$tabs.Items.Count)) {
            Add-CanvasCircle $Canvas ($right+0.74*$b) ($top+0.22*$bar) (0.07*$b) -Color $accent
        }
        Add-CanvasText $Canvas '‹' -X ($inset.Left+0.4*$b) -Y $base -Size (0.48*$b) -Color $fg -Typeface $global:TabFont
        Add-CanvasText $Canvas '›' -X ($right+0.4*$b) -Y $base -Size (0.48*$b) -Color $fg -Typeface $global:TabFont
    }
    Add-CanvasText $Canvas '+' -X ($right+$tabs.Start+0.36*$b) -Y ($base+0.04*$b) -Size (0.48*$b) -Color $fg -Typeface $global:TabFont
    Add-CanvasText $Canvas '⌄' -X ($gearLeft+0.25*$gear) -Y $base -Size (0.48*$gear) -Color $fg -Typeface $global:TabFont
    $global:ConsoleLayout = @{ Left=$inset.Left; Top=$gridTop; Width=$areaW; Height=$areaH; Unit=$gear }
    if ($settingsOpen) {
        Show-WorkspaceSettings $Canvas $inset.Left $gridTop $areaW $areaH $gear
        Show-AppMenu $Canvas
        return
    }
    if ($tabs.Active.App) {
        $view = $tabs.Active
        $app = $view.App
        $saved = Save-CanvasState $Canvas
        try {
            Move-CanvasOrigin $Canvas $inset.Left $gridTop
            if ((Set-CanvasClip $Canvas 0 0 $areaW $areaH) -and !$view.Failure) {
                $null = & $app.Draw $app.State $Canvas $areaW $areaH
                if ($app.State.Animating) {
                    # Budget the whole frame. Do not add a fixed wait after drawing.
                    $elapsed = [Diagnostics.Stopwatch]::GetElapsedTime($drawStart).TotalMilliseconds
                    $delay = [Math]::Max(1,[int][Math]::Floor(1000.0/120-$elapsed))
                    Start-LooperTimer -Name Canvas -Milliseconds $delay
                    if (!$app.Since) { $app.Since=$drawStart; $app.Frames=0; $app.DrawMs=0.0 }
                    $app.Frames++
                    $app.DrawMs += $elapsed
                    $seconds = [Diagnostics.Stopwatch]::GetElapsedTime($app.Since).TotalSeconds
                    if ($seconds -ge 2.0) {
                        if ($app.State -is [hashtable] -and $app.State.ContainsKey('LastFps')) { $app.State.LastFps=$app.Frames/$seconds }
                        Write-AndroidLog ('CANVAS frames={0} seconds={1:F2} meanDrawMs={2:F2}' -f $app.Frames,$seconds,($app.DrawMs/$app.Frames))
                        $app.Since=0
                    }
                }
                else {
                    $app.Since=0
                }
            }
        }
        catch { $view.Failure = $_.Exception.Message; Write-AndroidLog 'Canvas app draw failed' }
        finally { Restore-CanvasState $Canvas $saved }
        if ($view.Failure) {
            Add-CanvasText $Canvas $view.Failure -X $inset.Left -Y ($gridTop+$bar) -Size ($bar/5) -Color $fg
        }
        Show-AppMenu $Canvas
        return
    }
    if ($null -eq $global:ConsoleTextSize) { $global:ConsoleTextSize = [float]([Math]::Min($size.Width, $size.Height) / 30 * $tabs.Settings.Zoom / 100) }
    $textSize = [float]$global:ConsoleTextSize
    $cell = Get-TextCell $textSize
    # The grid always fits the visible area: whole cells only, nothing off the surface, no scroll bars.
    $cols = [Math]::Max(1, [int][Math]::Floor($areaW / $cell.Width)); $rows = [Math]::Max(1, [int][Math]::Floor($areaH / $cell.Height))
    $m = $global:ConsoleTabs.Active.Model
    Set-ConsoleScheme $scheme
    $m.SelectionColor=$scheme[3]
    if ($m.GetCols() -ne $cols -or $m.GetRows() -ne $rows) { $m.Resize($cols, $rows) }   # reflow
    if ($tabs.Active.Pty) {
        $pty = $tabs.Active.Pty
        if ($pty.Columns -ne $cols -or $pty.Rows -ne $rows) { Resize-PwshPty $pty $cols $rows }
    }
    elseif ($tabs.Settings.Highlight) { $m.SetEditorColors((Get-ConsoleHighlight $m.GetEditorText() $syntax)) } else { $m.SetEditorColors($null) }   # the prompt line, highlighted by SMA's tokens
    $frame = New-ConsoleFrame $m
    $cursor=$m.Compose($frame)
    $cw = [float]$cell.Width; $ch = [float]$cell.Height
    foreach ($op in (Compare-ConsoleFrame -Previous $null -Next $frame -Columns $m.GetCols() -Rows $m.GetRows())) {
        $x = [float]($inset.Left + $op.Col * $cw); $y = [float]($gridTop + $op.Row * $ch)
        if ($op.Kind -eq 'fill') {
            Add-CanvasRect $Canvas $x $y ([float]($x + $op.Count * $cw)) ([float]($y + $ch)) -Color (ConvertTo-CanvasColor $op.Bg)
        }
        elseif ($op.Text.Trim().Length -gt 0) {
            Add-CanvasText $Canvas $op.Text -X $x -Y ([float]($y + 0.8 * $ch)) -Size $textSize -Color (ConvertTo-CanvasColor $op.Fg)
        }
    }
    if ($cursor.Visible) {
        $cx=$inset.Left+$cursor.Col*$cw
        $cy=$gridTop+$cursor.Row*$ch
        Add-CanvasRect $Canvas $cx $cy ($cx+[Math]::Max(2.0,$cw/9.0)) ($cy+$ch) (ConvertTo-CanvasColor $scheme[2])
    }
    # The progress row: the first row whose first cell has palette background 11.
    $progressRow = -1
    for ($r = 0; $r -lt $m.GetRows(); $r++) { $w2 = $frame[($r * $m.GetCols()) * 3 + 2]; if ((($w2 -shr 24) -band 3) -eq 1 -and ($w2 -band 0xff) -eq 11) { $progressRow = $r; break } }
    $global:ConsoleLayout.CellW = $cw
    $global:ConsoleLayout.CellH = $ch
    Show-AppMenu $Canvas
    $global:ConsoleSurfaceWidth = $size.Width
    $global:ConsoleZoom = @{ AreaW = $areaW; AreaH = $areaH; WidthPerPx = $cw / $textSize; HeightPerPx = $ch / $textSize }
    if ($null -eq $global:ConsoleGestureInsets) { $global:ConsoleGestureInsets = Get-SystemBarInsets -Gestures }
    Write-AndroidLog ("CONSOLE DREW {0}x{1} cell {2:N1}x{3:N1} progressRow {4} insets {5},{6},{7},{8}" -f $m.GetCols(), $m.GetRows(), $cw, $ch, $progressRow, $inset.Left, $inset.Top, $inset.Right, $inset.Bottom)
}
# Consume every input event (an unread queue makes Android report the app as
# not responding) and log taps as console cells; hit regions come next.
# Gestures, one mode per touch, decided by the first movement and kept until lift:
#   vertical first  -> scroll by whole rows
#   horizontal first -> select by character from the touch-down cell; once the
#                       finger has moved a row vertically, by whole lines; lift copies
#   still for 500 ms -> long press: haptic and paste the clipboard into the editor
#   two fingers      -> pinch: text size and reflow
# Touches that start inside Android's edge-gesture zones are left to Android.
$global:G = @{ Mode = 'none' }
# The wall: a gesture-threshold haptic (API 34; REJECT before it) and a thud
# pitched for a phone speaker, which reproduces little below about 200 Hz:
# 140 ms, a tone falling 260 Hz to 110 Hz with its second harmonic, soft
# clipped for body, a 2 ms attack and a 45 ms decay. The haptic carries the low end.
# AAUDIO_USAGE_GAME (14): follows media volume, not the often-muted system volume.
$rate = Open-AudioOutput -Usage 14
$n = [int]($rate * 0.14); $global:ConsoleThud = [float[]]::new($n); $phase = 0.0; $peak = 0.0
for ($i = 0; $i -lt $n; $i++) {
    $sec = $i / $rate; $f = 180 + 240 * [Math]::Exp(-$sec / 0.035); $phase += 2 * [Math]::PI * $f / $rate
    $env = [Math]::Min(1.0, $sec / 0.002) * [Math]::Exp(-$sec / 0.05)
    $v = [Math]::Tanh(2.5 * ([Math]::Sin($phase) + 0.5 * [Math]::Sin(2 * $phase))) * $env
    $global:ConsoleThud[$i] = [float]$v; $peak = [Math]::Max($peak, [Math]::Abs($v))
}
for ($i = 0; $i -lt $n; $i++) { $global:ConsoleThud[$i] = [float](0.98 * $global:ConsoleThud[$i] / $peak) }   # peak at -0.2 dBFS
function global:Invoke-ConsoleWall {
    if ($global:ConsoleTabs.Settings.Haptics) { try { Invoke-HapticFeedback -Constant 'GESTURE_THRESHOLD_ACTIVATE' } catch { Invoke-HapticFeedback -Constant 'REJECT' } }
    if ($global:ConsoleTabs.Settings.Sound) { [void](Write-AudioOutput -Samples $global:ConsoleThud) }
}
Write-AndroidLog ("CONSOLE audio {0} Hz, thud {1} frames" -f $rate, $n)
$global:ConsoleDirty = $false; $global:ConsoleAtWall = $false
function global:Get-ConsoleCell([float] $X, [float] $Y) {
    $l = $global:ConsoleLayout
    @([int][Math]::Floor(($Y - $l.Top) / $l.CellH), [int][Math]::Floor(($X - $l.Left) / $l.CellW))
}
# PowerPad Step-TouchCoast, on the owning looper. No timer when idle.
Register-LooperTimer -Name SettingsCoast -OnElapsed {
    $v=$global:SettingsViewport
    if (!$v -or $v.Capture -or !$v.Speed -or $global:ConsoleTabs.Active -ne $global:ConsoleTabs.Settings) { return }
    $now=[Environment]::TickCount64
    $dt=[Math]::Min(0.05,($now-$v.Tick)/1000.0)
    $v.Tick=$now
    Move-SettingsViewport ($v.Speed*$dt)
    $v.Speed*=[Math]::Exp(-5.5*$dt)
    if ([Math]::Abs($v.Speed) -ge 0.1*$v.Unit) { Start-LooperTimer -Name SettingsCoast -Milliseconds 16 }
}
Register-LooperTimer -Name Canvas -OnElapsed {
    if ($global:ConsoleTabs.Active.App) { Request-WindowDraw }
}
Register-LooperTimer -Name Terminal -OnElapsed {
    $pending = $dirty = $false
    foreach ($tab in $global:ConsoleTabs.Items) {
        if (!$tab.Pty -or !$tab.Busy()) { continue }
        try {
            $text = Receive-PwshPty $tab.Pty
            if ($text.Length) {
                $reply = $tab.Model.Terminal.Feed($text)
                if ($reply -and $tab.Busy()) { Send-PwshPty $tab.Pty $reply }
                if ($tab -eq $global:ConsoleTabs.Active) { $dirty = $true }
            }
        }
        catch {
            $tab.Close()
            [void]$tab.Model.Terminal.Feed("`r`n$($_.Exception.Message)")
        }
        if ($tab.Busy()) { $pending = $true }
        else {
            $tab.Caption += " [$($tab.Pty.ExitCode)]"
            $tab.Attention = $tab -ne $global:ConsoleTabs.Active
            $dirty = $true
        }
    }
    if ($pending) { Start-LooperTimer -Name Terminal -Milliseconds 25 }
    if ($dirty) { Request-WindowDraw }
}
Register-LooperTimer -Name Command -OnElapsed {
    if ((Receive-ConsoleTabs $global:ConsoleTabs)) { Start-LooperTimer -Name Command -Milliseconds 40 }
    Request-WindowDraw
}
Register-ActivityDestroyHandler {
    Close-AndroidEditor
    Remove-AndroidTypeface $global:TabFont
    $global:TabFont = [IntPtr]::Zero
    foreach ($tab in $global:ConsoleTabs.Items) { $tab.Close() }
}

function global:Invoke-ConsoleCommand {
    if ($global:ConsoleTabs.Active.Session.Invocation) { return }
    $m = $global:ConsoleTabs.Active.Model
    $cmd = $m.Submit()
    $syntax=$global:Profiles.Syntax[(Get-ProfileChoice $global:Profiles $global:ConsoleTabs.Active.ProfileId Syntax)]
    $echo = if ($global:ConsoleTabs.Settings.Highlight) { Format-ConsoleHighlight $cmd $syntax } else { $cmd }
    $m.Write('Output', "PS> $echo`n")
    if ($cmd.Trim().Length -gt 0) {
        try {
            Start-ConsoleSubmission $global:ConsoleTabs.Active.Session -Text $cmd -Width $m.GetCols()
            $m.SetPrompt('Running> ')
            Start-LooperTimer -Name Command -Milliseconds 40
        }
        catch { $m.Write('Error', "$($_.Exception.Message)`n") }
    }
    Write-AndroidLog "CONSOLE RAN $($cmd.Length) chars"
    $global:ConsoleDirty = $true
}
$global:ConsoleKeyboard = $false
function global:Hide-WorkspaceKeyboard {
    Hide-SoftKeyboard
    Start-LooperTimer -Name Insets -Milliseconds 350
    if ($global:EditorTab) {
        Stop-LooperTimer -Name Editor
        $global:EditorTab.Model.EditorSetComposition('')
        $global:EditorTab = $null
        Close-AndroidEditor
    }
    $global:ConsoleKeyboard = $false
}
function global:Show-WorkspaceKeyboard {
    $tab = $global:ConsoleTabs.Active
    if ($tab.App) { return }
    if ($global:ConsoleTabs.Settings.Ime) {
        try {
            Open-AndroidEditor
            $global:EditorTab = $tab
            $global:Preedit = ''
            Start-LooperTimer -Name Editor -Milliseconds 40
        }
        catch { Write-AndroidLog "IME unavailable: $($_.Exception.Message)" }
    }
    Show-SoftKeyboard
    $global:ConsoleKeyboard = $true
    $global:KeyboardGrace = 5
    Start-LooperTimer -Name Insets -Milliseconds 160
}
# The served view can change insets without resizing the native surface.
Register-LooperTimer -Name Insets -OnElapsed {
    $bottom = (Get-SystemBarInsets -Keyboard).Bottom
    if ($bottom -ne $global:KeyboardInset) { Request-WindowDraw }
    if (!$global:ConsoleKeyboard) { return }
    if ($bottom -gt (Get-SystemBarInsets).Bottom) { $global:KeyboardGrace = 0 }
    elseif ($global:KeyboardGrace -gt 0) { $global:KeyboardGrace-- }
    else {
        if ($global:EditorTab) { Hide-WorkspaceKeyboard }
        $global:ConsoleKeyboard = $false
        return
    }
    Start-LooperTimer -Name Insets -Milliseconds 250
}
Register-LooperTimer -Name Editor -OnElapsed {
    $tab = $global:EditorTab
    if (!$tab -or $tab -ne $global:ConsoleTabs.Active) { return }
    try {
        $edit = Read-AndroidEditor
        $model = $tab.Model
        $preview = if ($edit.Composing) { $edit.Text } else { '' }
        $changed = $global:Preedit -cne $preview
        if ($changed) {
            $global:Preedit = $preview
            $model.EditorSetComposition($preview)
        }
        if (!$edit.Composing -and ($edit.Delete -or $edit.Text.Length)) {
            $changed = $true
            if ($tab.Pty) {
                if ($tab.Busy()) {
                    if ($edit.Delete) { Send-PwshPty $tab.Pty "`u{7f}" }
                    if ($edit.Text) { Send-PwshPty $tab.Pty ($edit.Text.Replace("`n","`r")) }
                }
            }
            else {
                if ($edit.Delete) { $model.EditorBackspace() }
                if ($edit.Text.EndsWith("`n")) {
                    $model.EditorInsert($edit.Text.Substring(0,$edit.Text.Length-1))
                    Invoke-ConsoleCommand
                }
                elseif ($edit.Text) { $model.EditorInsert($edit.Text) }
            }
        }
        if ($changed) { Request-WindowDraw }
        Start-LooperTimer -Name Editor -Milliseconds 40
    }
    catch { Hide-WorkspaceKeyboard; Write-AndroidLog 'IME input failed' }
}
function global:Switch-ConsoleKeyboard {
    if ($global:ConsoleKeyboard) { Hide-WorkspaceKeyboard } else { Show-WorkspaceKeyboard }
    if ($global:ConsoleTabs.Settings.Haptics) { Invoke-HapticFeedback }
}

# Holds, timed by the looper timer (no polling):
#   one finger, held still          -> paste
#   tap, then touch again and hold  -> Enter
#   two fingers, held still         -> show or hide the keyboard
Register-LooperTimer -OnElapsed {
    $g = $global:G
    switch ($g.Mode) {
        'pending' {
            $g.Mode = 'done'; if ($global:ConsoleTabs.Settings.Haptics) { Invoke-HapticFeedback }
            $text = Get-AndroidClipboard
            $tab = $global:ConsoleTabs.Active
            if ($text.Length -gt 0 -and $tab.Pty) {
                if ($tab.Busy()) { Send-PwshPty $tab.Pty ($tab.Model.Terminal.Paste($text)) }
            }
            elseif ($text.Length -gt 0) { $tab.Model.EditorInsert($text) }
            Write-AndroidLog ("CONSOLE PASTED {0} chars" -f $text.Length); Request-WindowDraw
        }
        'pending2' { $g.Mode = 'done'; if ($global:ConsoleTabs.Settings.Haptics) { Invoke-HapticFeedback }; Invoke-ConsoleCommand; Request-WindowDraw }
        'two' { $g.Mode = 'twodone'; Switch-ConsoleKeyboard }
    }
}
$global:G.LastTapTicks = 0L; $global:G.LastTapX = 0.0; $global:G.LastTapY = 0.0; $global:G.TpAcc = 0.0
Register-InputHandler -Handle {
    param($Event)
    $g = $global:G; $l = $global:ConsoleLayout
    if ($global:AppMenu) { return Invoke-AppMenuInput $Event }
    $settingsOpen = $global:ConsoleTabs.Active -eq $global:ConsoleTabs.Settings
    if (!$settingsOpen) { $m = $global:ConsoleTabs.Active.Model }
    # --- keys (hardware keyboard, or the soft keyboard's key events) ---
    if ($Event.Type -eq 'key') {
        if ($global:ConsoleKeyLog) { Write-AndroidLog ("KEY action {0} code {1} unicode {2} meta {3}" -f $Event.Action, $Event.KeyCode, $Event.Unicode, $Event.MetaState) }
        if ($settingsOpen -and $global:SettingsViewport) { $global:SettingsViewport.Speed=0.0 }
        if ($settingsOpen -and $Event.KeyCode -eq 4) {
            if ($Event.Action -eq 1) {
                if ($global:SettingsViewport.Expanded) { Invoke-SettingsAction $global:SettingsViewport.Expanded }
                else { Switch-ConsoleTab 2 }
            }
            return $true
        }
        if ($global:TabPress -and $Event.KeyCode -in 4,111) {
            $global:TabPress = $null
            Request-WindowDraw
            return $true
        }
        if ($Event.KeyCode -in 3, 4, 24, 25, 26, 164) { return $false }   # home, back, volume, power, mute stay with Android
        if ($Event.Action -ne 0) { return $true }                          # consume the up of keys we handle
        if ($Event.MetaState -band 0x1000) {
            if ($Event.KeyCode -in 92,93 -and !($Event.MetaState -band 0x10002)) {
                $tabs = $global:ConsoleTabs
                $step = if ($Event.KeyCode -eq 92) { -1 } else { 1 }
                if ($Event.MetaState -band 1) {
                    $index = $tabs.Items.IndexOf($tabs.Active)
                    $gap = if ($step -lt 0) { $index-1 } else { $index+2 }
                    if ($gap -ge 0 -and $gap -le $tabs.Items.Count) {
                        Switch-ConsoleTab 8 -Target $tabs.Active -Gap $gap
                    }
                }
                else { Switch-ConsoleTab $step }
                return $true
            }
            if (($Event.MetaState -band 1) -and $Event.KeyCode -eq 44) { Open-AppMenu; return $true }
            if ($Event.KeyCode -eq 55) { Switch-ConsoleTab 4; return $true }
            $shift = $Event.MetaState -band 1
            if ($Event.KeyCode -eq 61) { Switch-ConsoleTab (1 - 2*$shift); return $true }
            if ($shift -and $Event.KeyCode -in 8..16) {
                $index=$Event.KeyCode-8
                $keys=@($global:Profiles.Shells.Keys)
                if ($index -lt $keys.Count) { Switch-ConsoleTab 0 -Tool $keys[$index];return $true }
            }
            if ($shift -and $Event.KeyCode -eq 48) { Switch-ConsoleTab 0; return $true }
            if ($shift -and $Event.KeyCode -eq 51) { Switch-ConsoleTab 2; return $true }
        }
        if ($settingsOpen) {
            if ($Event.KeyCode -eq 111) { Switch-ConsoleTab 2 }
            elseif ($Event.KeyCode -in 21,22) {
                $p=$global:ConsoleTabs.Settings
                $step=if ($Event.KeyCode -eq 21) {-1} else {1}
                Invoke-SettingsAction (100+(($p.Category+$step+$p.Pages.Length)%$p.Pages.Length))
            }
            elseif ($Event.KeyCode -in 19,20,61 -and $global:SettingsLayout) {
                $p=$global:ConsoleTabs.Settings
                $v=$global:SettingsViewport
                $ids=$v.Commands.ToArray()
                $i=[Array]::IndexOf($ids,$p.FocusCommand)
                $reverse=$Event.KeyCode -eq 19 -or ($Event.KeyCode -eq 61 -and ($Event.MetaState -band 1))
                if ($reverse) { $i=[Math]::Max(0,$i)-1 } else { $i++ }
                $p.FocusCommand=$ids[($i+$ids.Length)%$ids.Length]
                $bounds=$v.Rect[$p.FocusCommand]
                if ($bounds[0] -lt $v.Top) { $v.Offset+=$bounds[0]-$v.Top }
                elseif ($bounds[1] -gt $v.End) { $v.Offset+=$bounds[1]-$v.End }
                Request-WindowDraw
            }
            elseif ($Event.KeyCode -in 23,62,66,160) { Invoke-SettingsAction $global:ConsoleTabs.Settings.FocusCommand }
            return $true
        }
        if ($global:ConsoleTabs.Active.App) {
            $view = $global:ConsoleTabs.Active
            $app = $view.App
            try {
                if (!$view.Failure -and (& $app.Input $app.State $Event 0 0)) { Request-WindowDraw; return $true }
            }
            catch { $view.Failure = $_.Exception.Message; Request-WindowDraw }
            return $false
        }
        $tab = $global:ConsoleTabs.Active
        # KeyCharacterMap marks a pending combining accent with the high bit.
        if ($Event.Unicode -lt 0) {
            $tab.Accent = $Event.Unicode -band 0x7fffffff
            if (!$m.Terminal) { $m.EditorSetComposition([char]::ConvertFromUtf32($tab.Accent)) }
            $global:ConsoleDirty = $true
            return $true
        }
        if ($tab.Accent -and ($Event.Unicode -gt 0 -or $Event.KeyCode -in 67,111,66,160,19,20,21,22)) {
            $accent = $tab.Accent
            $tab.Accent = 0
            $m.EditorSetComposition('')
            $global:ConsoleDirty = $true
            if ($Event.KeyCode -in 67,111) { return $true }
            if ($Event.Unicode -ge 32) {
                $joined = Join-AndroidDeadKey $accent $Event.Unicode
                if (!$m.Terminal) { $m.EditorInsert($joined) }
                elseif ($tab.Busy()) { Send-PwshPty $tab.Pty $joined }
                return $true
            }
        }
        if ($m.Terminal) {
            $inputText = $m.Terminal.Key($Event.KeyCode,$Event.Unicode,$Event.MetaState)
            if ($inputText -and $global:ConsoleTabs.Active.Busy()) { Send-PwshPty $global:ConsoleTabs.Active.Pty $inputText }
            return $true
        }
        if ($global:ConsoleTabs.Active.Session.Invocation -and ($Event.KeyCode -eq 111 -or
            ($Event.KeyCode -eq 31 -and ($Event.MetaState -band 0x1000)))) {
            Stop-ConsoleSubmission $global:ConsoleTabs.Active.Session
            return $true
        }
        switch ($Event.KeyCode) {
            { $_ -in 66, 160 } { Invoke-ConsoleCommand }                   # ENTER, NUMPAD_ENTER
            61 {
                [void](Invoke-ConsoleSessionCompletion $global:ConsoleTabs.Active.Session $m -Reverse:(($Event.MetaState -band 1) -ne 0))
            }
            67 { $m.EditorBackspace() }                                      # DEL
            112 { $m.EditorDelete() }                                        # FORWARD_DEL
            21 { $m.EditorMove(-1) }                                         # DPAD_LEFT
            22 { $m.EditorMove(1) }                                          # DPAD_RIGHT
            19 { $m.HistoryUp() }                                            # DPAD_UP
            20 { $m.HistoryDown() }                                          # DPAD_DOWN
            122 { $m.EditorHome() }                                          # MOVE_HOME
            123 { $m.EditorEnd() }                                           # MOVE_END
            default { if ($Event.Unicode -gt 0) { $m.EditorInsert([char]::ConvertFromUtf32($Event.Unicode)) } else { return $false } }
        }
        $global:ConsoleDirty = $true
        return $true
    }
    if ($null -eq $l) { return $true }
    $bar = $global:ConsoleBar
    if ($Event.Action -eq 0) {
        $global:TabPress = $null
        if ($Event.Y -ge $bar.Top -and $Event.Y -lt $l.Top) {
            $g.Mode = 'done'
            if ($bar.Tab -ne $global:ConsoleTabs.Active) { return $true }
            $tabs = $global:ConsoleTabs
            if ($Event.X -ge $bar.Gear) { Open-AppMenu; return $true }
            $x = $Event.X - $l.Left
            $right = $tabs.Start + $tabs.Visible*$tabs.Width
            $target = $tabs.Hit($x)
            if ($target) {
                $edge = $tabs.Start + ($tabs.Items.IndexOf($target)-$tabs.First+1)*$tabs.Width
                $action = $target -eq $tabs.Active -and ($tabs.CanClose() -or $bar.Busy) -and $x -ge $edge-$tabs.Button
                $global:TabPress = @{ Target=$target; Owner=$tabs.Active; X=$x; Y=$Event.Y; Edge=$edge
                    Action=$action; Busy=$bar.Busy; Drag=$false; Gap=-1; Width=$tabs.Width; First=$tabs.First
                    Left=$l.Left; Top=$l.Top; Count=$tabs.Items.Count }
            }
            elseif ($x -lt $tabs.Start) { Switch-ConsoleTab -1 }
            elseif ($x -lt $right+$tabs.Start) { Switch-ConsoleTab 1 }
            elseif ($x -lt $right+$tabs.Start+$tabs.Button) { Switch-ConsoleTab 0 }
            return $true
        }
    }
    elseif ($global:TabPress) {
        $tabs = $global:ConsoleTabs
        $press = $global:TabPress
        $x = $Event.X-$l.Left
        if ($Event.Pointers -gt 1 -or $Event.Action -eq 3 -or $press.Owner -ne $tabs.Active -or
            $press.Width -ne $tabs.Width -or $press.First -ne $tabs.First -or $press.Count -ne $tabs.Items.Count -or
            $press.Left -ne $l.Left -or $press.Top -ne $l.Top) { $press.Cancel = $true; $press.Gap = -1 }
        $inside = $Event.Y -ge $bar.Top -and $Event.Y -lt $l.Top -and $x -ge 0 -and $Event.X -lt $bar.Gear
        if (!$press.Cancel -and !$press.Action -and
            ([Math]::Abs($x-$press.X)+[Math]::Abs($Event.Y-$press.Y)) -ge 0.18*$tabs.Button) { $press.Drag = $true }
        if ($press.Drag) {
            $press.Gap = if ($inside -and !$press.Cancel) { $tabs.DropIndex($x) } else { -1 }
            Request-WindowDraw
        }
        if ($Event.Action -in 1,3) {
            $global:TabPress = $null
            if (!$inside -or $press.Cancel) { return $true }
            $target = $press.Target
            if ($press.Drag) { Switch-ConsoleTab 8 -Target $target -Gap $press.Gap }
            elseif ($tabs.Hit($x) -eq $target) {
                if ($press.Action) {
                    if ($x -ge $press.Edge-$tabs.Button -and $press.Busy -eq $target.Busy()) {
                        if ($press.Busy) { Switch-ConsoleTab 3 } else { Switch-ConsoleTab 2 }
                    }
                }
                elseif ($target -eq $tabs.Settings) { Switch-ConsoleTab 4 }
                elseif ($target -ne $tabs.Active) { Switch-ConsoleTab 7 -Target $target }
                elseif (!$settingsOpen) { Switch-ConsoleKeyboard }
            }
        }
        return $true
    }
    if ($global:ConsoleBar.Tab -ne $global:ConsoleTabs.Active) { return $true }
    if ($settingsOpen) {
        $v=$global:SettingsViewport
        if (!$v) { return $true }
        $command = Get-SettingsHit $Event.X $Event.Y
        $now=[Environment]::TickCount64
        if ($Event.Action -eq 0) {
            $v.Speed=0.0
            $v.Start=$v.Last=$Event.Y
            $v.Tick=$now
            $v.Drag=$false
            $v.Capture=$Event.Y -ge $v.Top -and $Event.X -ge $v.Rail
            $global:SettingsPress=$command
        }
        elseif ($Event.Action -eq 3 -or $Event.Pointers -gt 1) {
            $v.Speed=0.0;$v.Capture=$false;$global:SettingsPress=-1
        }
        elseif ($Event.Action -eq 8) {
            $v.Speed=0.0
            Move-SettingsViewport (-1.5*$v.Unit*$Event.VScroll)
        }
        elseif ($Event.Action -in 1,2) {
            if ($v.Capture -and ($v.Drag -or [Math]::Abs($v.Start-$Event.Y) -gt 0.12*$v.Unit)) {
                $v.Drag=$true
                $global:SettingsPress=-1
                $delta=$v.Last-$Event.Y
                if ($delta) {
                    $dt=[Math]::Max(1.0,[double]($now-$v.Tick))
                    $v.Speed=0.4*$v.Speed+0.6*[Math]::Clamp($delta*1000.0/$dt,(-28.0*$v.Unit),(28.0*$v.Unit))
                    $v.Last=$Event.Y;$v.Tick=$now
                    Move-SettingsViewport $delta
                }
                if ($Event.Action -eq 1) {
                    $v.Capture=$false
                    if ($now-$v.Tick -lt 100 -and [Math]::Abs($v.Speed) -gt $v.Unit) {
                        $v.Tick=$now
                        Start-LooperTimer -Name SettingsCoast -Milliseconds 16
                    }
                    else { $v.Speed=0.0 }
                }
            }
            elseif ($command -ne $global:SettingsPress) { $global:SettingsPress=-1 }
            elseif ($Event.Action -eq 1 -and $command -gt 0) { $v.Capture=$false; Invoke-SettingsAction $command }
        }
        return $true
    }
    $view = $global:ConsoleTabs.Active
    if ($view.App) {
        $app = $view.App
        try {
            if (!$view.Failure -and (& $app.Input $app.State $Event ($Event.X-$l.Left) ($Event.Y-$l.Top))) { Request-WindowDraw }
        }
        catch { $view.Failure = $_.Exception.Message; Request-WindowDraw }
        return $true
    }
    if ($m.Terminal) {
        if ($Event.Action -eq 0) {
            $g.Mode = 'pending'
            $g.X = $Event.X; $g.Y = $Event.Y
            Start-LooperTimer -Milliseconds 500
        }
        elseif ($Event.Action -eq 1 -and $g.Mode -eq 'pending') {
            Stop-LooperTimer
            $g.Mode = 'done'
            Show-WorkspaceKeyboard
        }
        elseif ($Event.Action -eq 3 -or $Event.Pointers -gt 1 -or
            [Math]::Abs($Event.X-$g.X) + [Math]::Abs($Event.Y-$g.Y) -gt $l.CellW) {
            Stop-LooperTimer
            $g.Mode = 'done'
        }
        return $true
    }
    # --- mouse (AINPUT_SOURCE_MOUSE 0x2002): drag selects, right click pastes, wheel scrolls ---
    if (($Event.Source -band 0x2002) -eq 0x2002) {
        switch ($Event.Action) {
            8 { $rows = [int][Math]::Round(3 * $Event.VScroll); if ($rows -ne 0) { $m.Scroll($rows); $global:ConsoleDirty = $true } }
            0 {
                if ($Event.Buttons -band 2) {
                    $text = Get-AndroidClipboard; if ($text.Length -gt 0) { $m.EditorInsert($text); $global:ConsoleDirty = $true }
                    $g.Mode = 'done'
                }
                else { $c = Get-ConsoleCell $Event.X $Event.Y; $g.Mode = 'mselect'; $g.MA = $c; $g.MF = $c; $m.ClearSelection(); $global:ConsoleDirty = $true }
            }
            2 {
                if ($g.Mode -eq 'mselect') {
                    $c = Get-ConsoleCell $Event.X $Event.Y
                    if ($null -ne $m.PositionAt($c[0], $c[1])) { $g.MF = $c }
                    $pa = $m.PositionAt($g.MA[0], $g.MA[1]); $pf = $m.PositionAt($g.MF[0], $g.MF[1])
                    if ($null -ne $pa -and $null -ne $pf -and ($g.MA[0] -ne $g.MF[0] -or $g.MA[1] -ne $g.MF[1])) { $m.SetSelection($pa, $pf, $false); $global:ConsoleDirty = $true }
                }
            }
            1 {
                if ($g.Mode -eq 'mselect' -and $m.HasSelection()) { $text = $m.SelectionText(); Set-AndroidClipboard -Text $text; Write-AndroidLog ("CONSOLE COPIED {0} chars, mouse" -f $text.Length) }
                $g.Mode = 'none'
            }
        }
        return $true
    }
    # --- touchpad gestures (classification TWO_FINGER_SWIPE 3, PINCH 5) ---
    if ($Event.Classification -eq 3 -and $Event.Action -eq 2) {
        $g.TpAcc = $g.TpAcc + $Event.GestureScrollY
        $rows = [int][Math]::Truncate($g.TpAcc / $l.CellH)
        if ($rows -ne 0) { $m.Scroll(-$rows); $g.TpAcc = $g.TpAcc - $rows * $l.CellH; $global:ConsoleDirty = $true }
        return $true
    }
    if ($Event.Classification -eq 5 -and $Event.Action -eq 2 -and $Event.PinchScale -gt 0) {
        $z = $global:ConsoleZoom; $max = [Math]::Floor([Math]::Min($z.AreaW / $z.WidthPerPx, $z.AreaH / $z.HeightPerPx))
        $size = [float][Math]::Min($max, [Math]::Max(6, $global:ConsoleTextSize * $Event.PinchScale))
        if ([Math]::Abs($size - $global:ConsoleTextSize) -ge 1) { $global:ConsoleTextSize = $size; $global:ConsoleDirty = $true }
        return $true
    }
    if ($Event.Action -eq 7 -or $Event.Action -eq 8) { return $true }   # hover, scroll from other pointers
    # --- touch: two fingers ---
    if ($Event.Pointers -ge 2) {
        $squared = if ($global:NativeDistance) { $global:NativeDistance.Invoke($Event.X,$Event.Y,$Event.X2,$Event.Y2) }
                   else { $global:GeometryType::DistanceSquared($Event.X,$Event.Y,$Event.X2,$Event.Y2) }
        $d = [Math]::Sqrt($squared)
        if ($g.Mode -notin 'two', 'pinch', 'twodone') {
            Stop-LooperTimer; $g.Mode = 'two'
            $global:ConsolePinch = @{ Distance = [Math]::Max(1.0, $d); Size = [float]$global:ConsoleTextSize }
            Start-LooperTimer -Milliseconds 500
            return $true
        }
        if ($g.Mode -eq 'twodone') { return $true }
        if ($g.Mode -eq 'two') {
            if ([Math]::Abs($d / $global:ConsolePinch.Distance - 1) -lt 0.08) { return $true }   # still a hold
            Stop-LooperTimer; $g.Mode = 'pinch'
        }
        if ($Event.Action -eq 2) {
            # Zoom in until one cell fills the visible area; zoom out to 6 px text.
            $z = $global:ConsoleZoom
            $max = [Math]::Floor([Math]::Min($z.AreaW / $z.WidthPerPx, $z.AreaH / $z.HeightPerPx))
            # Squared ratio: one confident pinch spans normal text to a single cell.
            $want = if ($global:NativePinch) { $global:NativePinch.Invoke($global:ConsolePinch.Size,$d,$global:ConsolePinch.Distance) }
                    else { $global:GeometryType::PinchSize($global:ConsolePinch.Size,$d,$global:ConsolePinch.Distance) }
            $size = [float][Math]::Min($max, [Math]::Max(6, $want))
            # One bump per arrival; the wall re-arms only after pulling back 10% from the limit.
            if (-not $global:ConsoleAtWall -and ($want -ge $max -or $want -le 6)) { Invoke-ConsoleWall; $global:ConsoleAtWall = $true }
            elseif ($global:ConsoleAtWall -and $want -lt 0.9 * $max -and $want -gt 6.6) { $global:ConsoleAtWall = $false }
            if ([Math]::Abs($size - $global:ConsoleTextSize) -ge 1) { $global:ConsoleTextSize = $size; $global:ConsoleDirty = $true }
        }
        return $true
    }
    # --- touch: one finger ---
    switch ($Event.Action) {
        0 {   # DOWN
            $edge = $global:ConsoleGestureInsets
            if ($Event.X -lt $edge.Left -or $Event.X -gt ($global:ConsoleSurfaceWidth - $edge.Right)) { $g.Mode = 'ignored'; return $false }
            $near = [Math]::Abs($Event.X - $g.LastTapX) -lt 1.5 * $l.CellW -and [Math]::Abs($Event.Y - $g.LastTapY) -lt 1.5 * $l.CellH
            $recent = ([DateTime]::UtcNow.Ticks - $g.LastTapTicks) -lt 3000000   # 300 ms
            $g.Mode = if ($near -and $recent) { 'pending2' } else { 'pending' }
            $g.X0 = $Event.X; $g.Y0 = $Event.Y; $g.LastY = $Event.Y; $g.ByLine = $false
            Start-LooperTimer -Milliseconds 500
        }
        2 {   # MOVE
            $dx = $Event.X - $g.X0; $dy = $Event.Y - $g.Y0
            if ($g.Mode -in 'pending', 'pending2') {
                if ([Math]::Max([Math]::Abs($dx), [Math]::Abs($dy)) -lt 0.6 * $l.CellW) { return $true }
                Stop-LooperTimer
                if ([Math]::Abs($dx) -ge 1.7 * [Math]::Abs($dy)) {
                    $c = Get-ConsoleCell $g.X0 $g.Y0
                    $g.Mode = if ($null -ne $m.PositionAt($c[0], $c[1])) { 'select' } else { 'none' }
                }
                elseif ([Math]::Abs($dy) -ge 1.7 * [Math]::Abs($dx)) { $g.Mode = 'scroll' }
                else { return $true }
            }
            if ($g.Mode -eq 'select') {
                # The selection follows the rows on screen: by character in reading
                # order, or once the finger has moved a row, whole visible rows.
                if ([Math]::Abs($dy) -ge $l.CellH) { $g.ByLine = $true }
                $a = Get-ConsoleCell $g.X0 $g.Y0; $c = Get-ConsoleCell $Event.X $Event.Y
                if ($null -ne $m.PositionAt($c[0], $c[1])) { $g.FocusCell = $c }
                $f = if ($null -ne $g.FocusCell) { $g.FocusCell } else { $a }
                if ($g.ByLine) {
                    $last = $m.GetCols() - 1
                    $forward = ($f[0] -gt $a[0]) -or ($f[0] -eq $a[0] -and $f[1] -ge $a[1])
                    if ($forward) { $m.SetSelection($m.PositionAt($a[0], 0), $m.PositionAt($f[0], $last), $false) }
                    else { $m.SetSelection($m.PositionAt($a[0], $last), $m.PositionAt($f[0], 0), $false) }
                }
                else { $m.SetSelection($m.PositionAt($a[0], $a[1]), $m.PositionAt($f[0], $f[1]), $false) }
                $global:ConsoleDirty = $true
            }
            elseif ($g.Mode -eq 'scroll') {
                $rows = [int][Math]::Truncate(($Event.Y - $g.LastY) / $l.CellH)
                if ($rows -ne 0) { $m.Scroll(-$rows); $g.LastY = $g.LastY + $rows * $l.CellH; $global:ConsoleDirty = $true }
            }
        }
        { $_ -eq 1 -or $_ -eq 3 } {   # UP, CANCEL
            Stop-LooperTimer
            if ($g.Mode -eq 'select' -and $Event.Action -eq 1) {
                $text = $m.SelectionText(); Set-AndroidClipboard -Text $text; if ($global:ConsoleTabs.Settings.Haptics) { Invoke-HapticFeedback }
                Write-AndroidLog ("CONSOLE COPIED {0} chars, {1}" -f $text.Length, $(if ($g.ByLine) { 'lines' } else { 'characters' }))
            }
            elseif ($Event.Action -eq 1 -and $g.Mode -in 'pending', 'pending2') {
                if ($m.HasSelection()) { $m.ClearSelection(); $global:ConsoleDirty = $true }
                elseif ($m.HitsPrompt(($Event.X-$l.Left),($Event.Y-$l.Top),$l.Width,$l.CellH,$l.Unit)) {
                    Show-WorkspaceKeyboard
                }
                $g.LastTapTicks = [DateTime]::UtcNow.Ticks; $g.LastTapX = $Event.X; $g.LastTapY = $Event.Y
            }
            $g.Mode = 'none'; $g.FocusCell = $null
        }
    }
    $true
} -AfterInput {
    if ($global:ConsoleDirty) { $global:ConsoleDirty = $false; Request-WindowDraw }
}
Write-AndroidLog 'CONSOLE handler registered'

# Start after registering the command and PTY timers.
try { Open-ConsoleTab }
catch {
    Open-ConsoleTab 'PowerShell'
    $global:ConsoleTabs.Active.Model.Write('Warning',"Default profile unavailable.`n")
}
if ($nativeError) { $global:ConsoleTabs.Active.Model.Write('Error', "Native processes unavailable: $nativeError`n") }
if ($global:ConsoleTabs.Pixel) {
    $shellTab = $global:ConsoleTabs.Active
    Open-PixelTab $global:ConsoleTabs
    if (!$global:ConsoleTabs.SelectPixel) { $global:ConsoleTabs.Select($shellTab) }
}
if ($global:ConsoleTabs.Settings.FullPage) {
    $global:ConsoleTabs.OpenSettings()
    $global:ConsoleTabs.Settings.FullPage=$false
}
$global:ConsoleDirty = $true
if ($InitialWorkspace) {
    $panelType = $InitialWorkspace.GetType().Assembly.GetType('AndroidSettings')
    if ($panelType -and $panelType::Current) {
        Connect-AndroidSurface $panelType::Current.Window $panelType::Current.Queue
    }
}
Request-WindowDraw
