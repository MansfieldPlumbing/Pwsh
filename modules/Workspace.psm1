class WorkspaceTab {
    [int] $Id
    [string] $Caption
    [bool] $Attention
    [int] $Accent
    [bool] Busy() { return $false }
    [void] Close() {}
}

# PowerPadSettingCard's title, subtitle and operation are shared by all
# viewports. The host owns measurement and hit regions, never preference IDs.
class SettingCard {
    [int] $Page
    [int] $Command
    [string] $Kind
    [string] $Title
    [string] $Subtitle
    SettingCard([int]$Group,[int]$Id,[string]$Control,[string]$Name,[string]$Hint) {
        $this.Page=$Group
        $this.Command=$Id
        $this.Kind=$Control
        $this.Title=$Name
        $this.Subtitle=$Hint
    }
}

class SettingsTab : WorkspaceTab {
    [string[]] $Pages = @('Appearance','Input','Tabs','Profiles')
    [SettingCard[]] $Cards
    [int[]] $Accents = @(0xff60cdff,0xffb9a1ff,0xff6ee7b7,0xffffb86b)
    [string[]] $AccentNames = @('Sky','Iris','Mint','Amber')
    [int] $ColorIndex
    [bool] $Compact
    [bool] $Adjacent
    [bool] $Indicators = $true
    [bool] $FullPage
    [int] $FocusCommand = -1
    [int] $Category
    [int] $Zoom = 100
    [bool] $Highlight = $true
    [bool] $Sound = $true
    [bool] $Haptics = $true
    [bool] $Ime
    [string] $Path
    [string] $Warning

    # Shared with Show-WorkspaceSettings. Keep card order, actions and
    # colors together across the Canvas and pre-runspace presentations.
    [string[]] $Labels = @('Text size','Syntax highlighting','Scroll boundary sound','Touch vibration','IME composition')
    [string[]] $Sections = @('Appearance','Feedback')
    [int] $CardColor = 0xff303030
    [int] $PageColor = 0xff202020
    [int] $AccentColor = 0xff60cdff
    [int] $LabelColor = 0xfff5f5f5
    [int] $HintColor = 0xffbbbbbf

    [bool] Enabled([int] $Row) {
        if ($Row -eq 1) { return $this.Highlight }
        if ($Row -eq 2) { return $this.Sound }
        if ($Row -eq 3) { return $this.Haptics }
        if ($Row -eq 4) { return $this.Ime }
        if ($Row -eq 11) { return $this.Compact }
        if ($Row -eq 12) { return $this.Adjacent }
        if ($Row -eq 13) { return $this.Indicators }
        return $false
    }

    [int] Track([int] $Row) {
        if ($this.Enabled($Row)) { return $this.AccentColor }
        return 0xff686868
    }

    [int] Thumb([int] $Row) {
        if ($this.Enabled($Row)) { return 0xff122638 }
        return $this.LabelColor
    }

    SettingsTab() {
        $this.Caption = 'Settings'
        $this.Cards = [SettingCard[]]@(
            [SettingCard]::new(0,6,'Zoom',$this.Labels[0],'Tap the value to reset'),
            [SettingCard]::new(0,20,'Palette','Accent color','Tabs and controls'),
            [SettingCard]::new(0,1,'Toggle',$this.Labels[1],'Color PowerShell commands'),
            [SettingCard]::new(1,4,'Toggle',$this.Labels[4],'Compose text before sending'),
            [SettingCard]::new(1,3,'Toggle',$this.Labels[3],'Feedback for gestures'),
            [SettingCard]::new(1,2,'Toggle',$this.Labels[2],'Play at the end of scrollback'),
            [SettingCard]::new(2,11,'Toggle','Compact tabs','Fit more tabs in the strip'),
            [SettingCard]::new(2,12,'Toggle','Insert after current tab','Keep related sessions together'),
            [SettingCard]::new(2,13,'Toggle','Activity indicators','Mark completed background jobs'),
            [SettingCard]::new(3,30,'Choice','Default profile','New tab and startup'),
            [SettingCard]::new(3,31,'Choice','Edit profile','Defaults apply to all'),
            [SettingCard]::new(3,32,'Choice','Color scheme','Terminal palette'),
            [SettingCard]::new(3,33,'Choice','Syntax theme','PowerShell tokens'))
    }

    [void] Load([string] $File) {
        $this.Path = $File
        if (![IO.File]::Exists($File)) { return }
        try {
            $bytes = [IO.File]::ReadAllBytes($File)
            $legacy = $bytes.Length -eq 5 -and $bytes[0] -eq 1
            $v3 = $bytes.Length -eq 10 -and $bytes[0] -eq 3
            if ($v3 -and ($bytes[6] -ge $this.Accents.Length -or $bytes[7] -gt 1 -or $bytes[8] -gt 1 -or $bytes[9] -gt 1)) { throw 'Invalid workspace options' }
            $current = ($v3 -or ($bytes.Length -eq 6 -and $bytes[0] -eq 2)) -and $bytes[5] -le 1
            if ((!$legacy -and !$current) -or $bytes[1] -lt 60 -or $bytes[1] -gt 180 -or
                $bytes[2] -gt 1 -or $bytes[3] -gt 1 -or $bytes[4] -gt 1) { throw 'Invalid preferences' }
            $this.Zoom = $bytes[1]
            $this.Highlight = $bytes[2]
            $this.Sound = $bytes[3]
            $this.Haptics = $bytes[4]
            $this.Ime = $current -and $bytes[5]
            $this.ColorIndex = 0
            $this.Compact = $false
            $this.Adjacent = $false
            $this.Indicators = $true
            if ($v3) {
                $this.ColorIndex = $bytes[6]
                $this.Compact = $bytes[7]
                $this.Adjacent = $bytes[8]
                $this.Indicators = $bytes[9]
            }
            $this.AccentColor = $this.Accents[$this.ColorIndex]
        }
        catch { $this.Warning = 'Could not read preferences' }
    }

    [void] Change([int] $Command) {
        switch ($Command) {
            1 { $this.Highlight = !$this.Highlight }
            2 { $this.Sound = !$this.Sound }
            3 { $this.Haptics = !$this.Haptics }
            4 { $this.Ime = !$this.Ime }
            5 { $this.Zoom = [Math]::Max(60,$this.Zoom-10) }
            6 { $this.Zoom = 100 }
            7 { $this.Zoom = [Math]::Min(180,$this.Zoom+10) }
            11 { $this.Compact = !$this.Compact }
            12 { $this.Adjacent = !$this.Adjacent }
            13 { $this.Indicators = !$this.Indicators }
            { $_ -ge 20 -and $_ -le 23 } {
                $this.ColorIndex = $Command-20
                $this.AccentColor = $this.Accents[$this.ColorIndex]
            }
            default { throw [ArgumentOutOfRangeException]::new('Command') }
        }
        $this.Save()
    }

    [void] Save() {
        try {
            $temp = $this.Path + '.tmp'
            [IO.File]::WriteAllBytes($temp, [byte[]]@(3,$this.Zoom,$this.Highlight,$this.Sound,$this.Haptics,$this.Ime,$this.ColorIndex,$this.Compact,$this.Adjacent,$this.Indicators))
            [IO.File]::Move($temp,$this.Path,$true)
            $this.Warning = ''
        }
        catch { $this.Warning = 'Changes apply until restart' }
    }
}

class TabStrip {
    [Collections.Generic.List[WorkspaceTab]] $Items = [Collections.Generic.List[WorkspaceTab]]::new()
    [WorkspaceTab] $Active
    hidden [int] $ReturnId
    hidden [int] $NextId = 1
    [int] $First
    [int] $Visible
    [float] $Width
    [float] $Button
    [float] $Start

    [void] Add([WorkspaceTab] $Tab) {
        if ($this.Items.Contains($Tab)) { throw 'Tab already open.' }
        $Tab.Id = $this.NextId++
        if ($this.InsertAdjacent() -and $null -ne $this.Active) {
            $this.Items.Insert($this.Items.IndexOf($this.Active)+1,$Tab)
        }
        else { $this.Items.Add($Tab) }
        $this.Select($Tab)
    }

    [void] Select([WorkspaceTab] $Tab) {
        if (!$this.Items.Contains($Tab)) { throw 'Tab is not open.' }
        if ($Tab -is [SettingsTab] -and $null -ne $this.Active -and $this.Active -ne $Tab) {
            $this.ReturnId = $this.Active.Id
        }
        $this.Active = $Tab
        $Tab.Attention = $false
    }

    [bool] HasAttention([int] $From, [int] $Until) {
        for ($i=$From; $i -lt $Until; $i++) {
            if ($this.Items[$i].Attention) { return $true }
        }
        return $false
    }

    [bool] InsertAdjacent() { return $false }
    [bool] CompactTabs() { return $false }

    [void] Arrange([float] $Available, [float] $Height) {
        $this.Button = [Math]::Min($Height, $Available / 6.0)
        if ($this.CompactTabs()) { $this.Button = [float]($this.Button*0.80) }
        $count = $this.Items.Count
        $slots = [int][Math]::Floor(($Available - $this.Button) / (2.9 * $this.Button))
        $this.Start = 0
        if ($count -gt $slots) {
            # Reserve room for two titles and the three navigation buttons.
            # PowerPad keeps the selected title visible as the strip overflows.
            $this.Button = [float][Math]::Min([double]$this.Button,$Available/7.91)
            $this.Start = $this.Button
            $slots = [Math]::Max(1, [int][Math]::Floor(($Available - 3*$this.Button) / (2.45*$this.Button)))
        }
        $this.Visible = [Math]::Min($slots, $count)
        $index = $this.Items.IndexOf($this.Active)
        $this.First = [Math]::Max(0, [Math]::Min($count-$this.Visible, [Math]::Clamp($this.First, $index-$this.Visible+1, $index)))
        $this.Width = [Math]::Min(4.2*$this.Button, ($Available-$this.Button-2*$this.Start)/$this.Visible)
    }

    [WorkspaceTab] Hit([float] $X) {
        $i = [int][Math]::Floor(($X-$this.Start)/$this.Width)
        if ($i -lt 0 -or $i -ge $this.Visible) { return $null }
        return $this.Items[$this.First+$i]
    }

    # PowerPad's Get-TabDropIndex uses gaps between titles, before removal.
    [int] DropIndex([float] $X) {
        if ($this.Visible -lt 1 -or $this.Width -le 0) { return -1 }
        $gap = [int][Math]::Floor(($X-$this.Start)/$this.Width + 0.5)
        return $this.First + [Math]::Clamp($gap,0,$this.Visible)
    }

    [bool] MoveTab([int] $Id,[int] $Gap) {
        if ($Gap -lt 0 -or $Gap -gt $this.Items.Count) { return $false }
        for ($i=0;$i -lt $this.Items.Count;$i++) {
            $tab = $this.Items[$i]
            if ($tab.Id -ne $Id) { continue }
            $to = $Gap
            if ($to -gt $i) { $to-- }
            if ($to -ne $i) {
                $this.Items.RemoveAt($i)
                $this.Items.Insert($to,$tab)
            }
            $this.Select($tab)
            return $true
        }
        return $false
    }

    [void] Cycle([int] $Step) {
        $count = $this.Items.Count
        $this.Select($this.Items[($this.Items.IndexOf($this.Active) + $Step % $count + $count) % $count])
    }

    [bool] CanClose() { return $this.Items.Count -gt 1 }

    [bool] Close() {
        if (!$this.CanClose() -or $this.Active.Busy()) { return $false }
        $index = $this.Items.IndexOf($this.Active)
        $this.Active.Close()
        $this.Items.RemoveAt($index)
        if ($this.Active -is [SettingsTab]) {
            foreach ($candidate in $this.Items) {
                if ($candidate.Id -eq $this.ReturnId) { $this.Select($candidate); return $true }
            }
        }
        $this.Select($this.Items[[Math]::Max(0, $index - 1)])
        return $true
    }

}

class ConsoleTabs : TabStrip {
    # Optional typed PixelSession from the pre-runspace presenter. Kept
    # opaque here so the plain console build can omit the graphics types.
    [object] $Pixel
    [bool] $SelectPixel
    [SettingsTab] $Settings = [SettingsTab]::new()

    # The host lays out one pixel surface. A terminal chooses its own cell
    # size inside that surface. A graphical app receives the pixels directly.
    [float] $ContentWidth
    [float] $ContentHeight
    [float] $ContentTop
    [float] $BarHeight
    [float] $MenuWidth

    # Pixel deltas can be fractional on scaled surfaces. Keep the two
    # independent products separate so the caller decides when to take sqrt.
    static [double] DistanceSquared([double] $x, [double] $y, [double] $otherX, [double] $otherY) {
        [double] $dx = $otherX - $x
        [double] $dy = $otherY - $y
        return $dx * $dx + $dy * $dy
    }

    static [double] PinchSize([double] $size, [double] $distance, [double] $initial) {
        [double] $ratio = $distance / $initial
        return $size * ($ratio * $ratio)
    }

    static [ConsoleTabs] Open([string] $Directory) {
        $workspace = [ConsoleTabs]::new()
        $workspace.Settings.Load([IO.Path]::Combine($Directory,'workspace.prefs'))
        return $workspace
    }

    [bool] Layout([int] $WidthPx, [int] $HeightPx, [int] $Left, [int] $Top, [int] $Right, [int] $Bottom) {
        $w = $WidthPx - $Left - $Right
        $h = $HeightPx - $Top - $Bottom
        if ($w -le 0 -or $h -le 0 -or $this.Items.Count -eq 0) { return $false }
        $this.BarHeight = [float][Math]::Min($h / 5.0, [Math]::Min($WidthPx,$HeightPx) / 8.0)
        $this.MenuWidth = [float][Math]::Min([double]$this.BarHeight, $w / 7.0)
        $this.ContentTop = [float]$Top + $this.BarHeight
        $this.ContentWidth = [float]$w
        $this.ContentHeight = [float]$h - $this.BarHeight
        $this.Arrange($this.ContentWidth - $this.MenuWidth, $this.BarHeight)
        return $true
    }

    [IO.FileInfo[]] Apps([string] $Root) {
        $result = [Collections.Generic.List[IO.FileInfo]]::new()
        if (!$Root) { return $result.ToArray() }
        $folder = [IO.DirectoryInfo]::new([IO.Path]::Combine($Root,'Apps'))
        if (!$folder.Exists -or $folder.LinkTarget) { return $result.ToArray() }
        foreach ($file in $folder.EnumerateFiles()) {
            if ($file.Extension -ceq '.ps1' -and !$file.LinkTarget -and !$file.Name.StartsWith('.')) {
                $result.Add($file)
            }
        }
        return $result.ToArray()
    }

    [bool] InsertAdjacent() { return $this.Settings.Adjacent }
    [bool] CompactTabs() { return $this.Settings.Compact }

    [void] OpenSettings() {
        if ($this.Items.Contains($this.Settings)) { $this.Select($this.Settings) }
        else { $this.Add($this.Settings) }
    }

    [bool] CanClose() {
        return $this.Items.Count -gt 1 -and ([object]::ReferenceEquals($this.Active, $this.Settings) -or
            $this.Items.Count -gt 2 -or !$this.Items.Contains($this.Settings))
    }
}

# Position is a fraction of available travel, not a phone coordinate.
# Size 0 is standard, 1 large, 2 compact. Unplaced controls stay docked.
class ControlDeck {
    [string] $Path
    [byte[]] $Data
    [bool] $Editing
    [int] $Selected
    [int] $Width
    [int] $Height
    [int] $Unit
    [double] $DownX
    [double] $DownY
    [double] $FromX
    [double] $FromY
    [bool] $Dragged
    [bool] $Changed
    [int] $Held

    [void] Open([string] $File,[int] $Count) {
        if ($Count -lt 0 -or $Count -gt 12) { throw 'Expected up to twelve controls' }
        $this.Path = $File
        $this.Data = [byte[]]::new(4*($Count+1))
        $this.Data[0] = 1
        if (![IO.File]::Exists($File)) { return }
        try {
            $saved = [IO.File]::ReadAllBytes($File)
            if ($saved.Length -ne $this.Data.Length -or $saved[0] -ne 1) { return }
            for ($i=1;$i -le $Count;$i++) {
                if ($saved[$i*4] -gt 1 -or $saved[$i*4+3] -gt 2) { return }
            }
            $this.Data = $saved
        }
        catch { return }
    }

    [bool] Save() {
        try {
            $temp = $this.Path + '.tmp'
            [IO.File]::WriteAllBytes($temp,$this.Data)
            [IO.File]::Move($temp,$this.Path,$true)
            return $true
        }
        catch { return $false }
    }

    [void] Reset() {
        [Array]::Clear($this.Data,4,$this.Data.Length-4)
        $this.Selected = 0
        $this.Changed = $true
    }

    [double] Scale([int] $Id) {
        $size = $this.Data[$Id*4+3]
        if ($size -eq 1) { return 1.24 }
        if ($size -eq 2) { return 0.82 }
        return 1.0
    }

    [double] TravelX([int] $Id) { return [Math]::Max(1.0,$this.Width-$this.Unit*1.82*$this.Scale($Id)) }
    [double] TravelY([int] $Id) { return [Math]::Max(1.0,$this.Height-$this.Unit*$this.Scale($Id)) }

    [double] X([int] $Id) {
        if ($this.Data[4*$Id] -ne 0) { return $this.TravelX($Id)*$this.Data[4*$Id+1]/255.0 }
        $col = ($Id-1)%3
        return [Math]::Clamp(($col+0.5)*$this.Width/3.0-$this.Unit*0.91,0.0,$this.TravelX($Id))
    }

    [double] Y([int] $Id) {
        if ($this.Data[4*$Id] -ne 0) { return $this.TravelY($Id)*$this.Data[4*$Id+2]/255.0 }
        $rows = [Math]::Ceiling(($this.Data.Length-4)/12.0)
        $row = [Math]::Floor(($Id-1)/3.0)
        return [Math]::Max(0.0,$this.Height-($rows-$row)*$this.Unit*1.25)
    }

    [void] Edit([int] $Id,[int] $Phase,[double] $Xpos,[double] $Ypos) {
        if (!$this.Editing -or $Id -lt 1 -or $Id*4 -ge $this.Data.Length) { return }
        if ($Phase -eq 0 -and !$this.Selected) {
            $this.Selected = $Id
            $this.DownX = $Xpos
            $this.DownY = $Ypos
            $this.FromX = $this.X($Id)
            $this.FromY = $this.Y($Id)
            $this.Dragged = $false
            return
        }
        if ($Id -ne $this.Selected) { return }
        if ($Phase -eq 3) { $this.Selected = 0; return }
        $dx = $Xpos-$this.DownX
        $dy = $Ypos-$this.DownY
        if ($dx*$dx+$dy*$dy -gt $this.Unit*$this.Unit*0.01) { $this.Dragged = $true }
        $at = $Id*4
        if ($Phase -eq 1) {
            if (!$this.Dragged) { $this.Data[$at+3] = [byte](($this.Data[$at+3]+1)%3) }
            $this.Selected = 0
        }
        if (!$this.Dragged) { $dx = 0.0; $dy = 0.0 }
        $this.Data[$at] = 1
        $this.Data[$at+1] = [byte][Math]::Round([Math]::Clamp(($this.FromX+$dx)/$this.TravelX($Id),0.0,1.0)*255.0)
        $this.Data[$at+2] = [byte][Math]::Round([Math]::Clamp(($this.FromY+$dy)/$this.TravelY($Id),0.0,1.0)*255.0)
        $this.Changed = $true
    }
}

# One application instance can outlive many presenters. These delegates bind
# the exact PSC-emitted methods once. No event requires a name lookup in SMA.
class PixelSession {
    [Action[int,int,double,double,long]] $Pointer
    [Func[int,int,int,bool]] $Key
    [Func[string[]]] $Labels
    [Action[int]] $Input
    [Func[int[],int,int,double,bool]] $Frame
    [int[]] $Pixels
    [int] $Width
    [int] $Height
    [long] $Last
    [bool] $Running
    [int] $Count

    [void] Attach([int] $W,[int] $H) {
        if ($W -le 0 -or $H -le 0 -or $W -gt 2048 -or $H -gt 2048) { throw 'Invalid surface' }
        $this.Width = $W
        $this.Height = $H
        $this.Pixels = [int[]]::new($W*$H)
        $this.Last = 0
        $this.Running = $true
    }

    [bool] Draw([long] $Now) {
        if (!$this.Running -or $null -eq $this.Pixels) { return $false }
        $seconds = 0.0
        if ($this.Last -gt 0) {
            $seconds = [Math]::Clamp(($Now-$this.Last)/[double][Diagnostics.Stopwatch]::Frequency,0.0,0.1)
        }
        $this.Last = $Now
        $more = $this.Frame.Invoke($this.Pixels,$this.Width,$this.Height,$seconds)
        if (!$more) { $this.Last = 0 }
        $this.Count++
        return $more
    }

    [void] Detach() {
        $this.Running = $false
        $this.Last = 0
        $this.Pixels = $null
    }
}

# Compiled entry for the optional Settings-first launch. The owning activity
# supplies typed calls to the platform JNI table. Only Dialog is a global ref.
class AndroidSettings {
    [ConsoleTabs] $Workspace
    [IntPtr] $Activity
    [IntPtr] $Window
    [IntPtr] $Queue
    [IntPtr] $Dialog
    [IntPtr] $Env
    [IntPtr] $Peer
    [Func[IntPtr,IntPtr,IntPtr]] $FindClass
    [Func[IntPtr,IntPtr,IntPtr]] $GetObjectClass
    [Func[IntPtr,IntPtr,IntPtr]] $NewGlobalRef
    [Action[IntPtr,IntPtr]] $DeleteGlobalRef
    [Func[IntPtr,byte]] $ExceptionCheck
    [Action[IntPtr]] $ExceptionClear
    [Func[IntPtr,IntPtr,IntPtr]] $NewStringUTF
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $GetMethodID
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $NewObjectA
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $CallObjectMethodA
    [Action[IntPtr,IntPtr,IntPtr,IntPtr]] $CallVoidMethodA
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,int]] $CallIntMethodA
    [Func[IntPtr,int,int]] $PushLocalFrame
    [Func[IntPtr,IntPtr,IntPtr]] $PopLocalFrame
    [Action[string]] $Log
    [Func[IntPtr,object,int]] $Launch

    static [AndroidSettings] $Current

    [void] Report([string] $Message) {
        $sma = ' absent'
        foreach ($assembly in [AppDomain]::CurrentDomain.GetAssemblies()) {
            if ($assembly.GetName().Name -eq 'System.Management.Automation') { $sma = ' loaded' }
        }
        $this.Log.Invoke($Message + ' SMA' + $sma)
    }

    [void] Begin([IntPtr] $NativeActivity,[object] $Initial) {
        # A new activity can attach before Android destroys the old one.
        # Revoke the prior presenter while its UI thread still owns the refs.
        $previous = [AndroidSettings]::Current
        if ($null -ne $previous) {
            [AndroidSettings]::Current = $null
            $previous.Dismiss()
        }
        $this.Activity = $NativeActivity
        $this.Env = [Runtime.InteropServices.Marshal]::ReadIntPtr($NativeActivity,16)
        $this.Peer = [Runtime.InteropServices.Marshal]::ReadIntPtr($NativeActivity,24)
        $this.Workspace = [ConsoleTabs]$Initial
        [AndroidSettings]::Current = $this
        if ($this.PushLocalFrame.Invoke($this.Env,320) -lt 0) { $this.Check('PushLocalFrame'); throw 'Local frame unavailable' }
        try {
            if ($null -ne $this.App) { $this.PresentApp() }
            else { $this.Show() }
        }
        finally { [void]$this.PopLocalFrame.Invoke($this.Env,[IntPtr]::Zero) }
    }

    static [void] Event([IntPtr] $Owner,[IntPtr] $Value,[int] $Slot) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Activity -ne $Owner) { return }
        try {
            if ($Slot -eq 3 -and $panel.Image -ne [IntPtr]::Zero) { $panel.Pause() }
            elseif ($Slot -eq 1 -and $panel.Image -ne [IntPtr]::Zero) {
                $panel.App.Running = $true
                $panel.RequestFrame()
            }
            elseif ($Slot -eq 7) { $panel.Window = $Value }
            elseif ($Slot -eq 10) { $panel.Window = [IntPtr]::Zero }
            elseif ($Slot -eq 11) { $panel.Queue = $Value }
            elseif ($Slot -eq 12) { $panel.Queue = [IntPtr]::Zero }
            elseif ($Slot -eq 5) {
                [AndroidSettings]::Current = $null
                $panel.Dismiss()
                $panel.Report('WORKSPACE Settings destroyed')
            }
        }
        catch { $panel.Log.Invoke('Settings lifecycle failed') }
    }

    static [void] Click([IntPtr] $ThreadEnv,[IntPtr] $Sender,[IntPtr] $View) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Env -ne $ThreadEnv -or $panel.Dialog -eq [IntPtr]::Zero) { return }
        try {
            if ($panel.IsSameObject.Invoke($ThreadEnv,$Sender,$panel.Peer) -eq 0) { return }
            $cl = $panel.GetObjectClass.Invoke($ThreadEnv,$View)
            $panel.Check('View')
            $id = $panel.Lookup($cl,'getId','()I')
            $command = $panel.CallIntMethodA.Invoke($ThreadEnv,$View,$id,[IntPtr]::Zero)
            $panel.Check('getId')
            if ($command -ge 101 -and $panel.Image -ne [IntPtr]::Zero) {
                $panel.App.Input.Invoke($command-100)
                $panel.App.Input.Invoke(100-$command)
                $panel.RequestFrame()
            }
            elseif ($command -eq 25) {
                $panel.Dismiss()
                $panel.ShowControls = !$panel.ShowControls
                $panel.PresentApp()
            }
            elseif ($command -eq 22 -or $command -eq 24) {
                $panel.EditControls($command -eq 24)
            }
            elseif ($command -eq 20 -or $command -eq 21) {
                $panel.Dismiss()
                if ($command -eq 20) { $panel.PresentApp() }
                else { $panel.Show() }
            }
            elseif ($command -eq 8 -or $command -eq 26 -or $command -eq 27) {
                $panel.Workspace.Settings.FullPage = $command -eq 27
                $panel.Workspace.SelectPixel = $command -eq 26
                $panel.Report('WORKSPACE requested PowerShell')
                $panel.Workspace.Pixel = $panel.App
                $panel.Dismiss()
                $table = [Runtime.InteropServices.Marshal]::ReadIntPtr($panel.Activity)
                [Runtime.InteropServices.Marshal]::WriteIntPtr($table,40,[IntPtr]::Zero)
                try { [void]$panel.Launch.Invoke($panel.Activity,$panel.Workspace) }
                finally { [AndroidSettings]::Current = $null }
            }
            elseif ($command -eq 9) {
                $panel.Dismiss()
                $panel.Set($panel.Peer,'finish','()V',[IntPtr]::Zero)
            }
            else {
                $panel.Workspace.Settings.Change($command)
                if ($command -le 4) { $panel.SwitchStyle($View,$command) }
                $panel.Title()
                $panel.Report('WORKSPACE Settings changed')
            }
        }
        catch { $panel.Log.Invoke('Settings click failed ' + $_.Exception.Message) }
    }

    [Func[IntPtr,IntPtr,IntPtr,byte]] $IsSameObject

    [PixelSession] $App
    [IntPtr] $Image
    [IntPtr] $Bitmap
    [IntPtr] $Colors
    [IntPtr] $UpdatePixels
    [IntPtr] $Redraw
    [IntPtr] $Schedule
    [IntPtr] $Cancel
    [IntPtr] $FrameArgs
    [bool] $Queued
    [Func[IntPtr,int,IntPtr]] $NewIntArray
    [Action[IntPtr,IntPtr,int,int,IntPtr]] $SetIntArrayRegion
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $GetStaticMethodID
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $GetStaticFieldID
    [Func[IntPtr,IntPtr,IntPtr,IntPtr]] $GetStaticObjectField
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,IntPtr]] $CallStaticObjectMethodA
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,byte]] $CallBooleanMethodA

    [IntPtr] PlatformClass([string] $Name) {
        $p = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Name)
        try {
            $cl = $this.FindClass.Invoke($this.Env,$p)
            $this.Check($Name)
            return $cl
        }
        finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($p) }
    }

    [IntPtr] Keep([IntPtr] $Local) {
        if ($Local -eq [IntPtr]::Zero) { throw 'Missing graphic resource' }
        $ref = $this.NewGlobalRef.Invoke($this.Env,$Local)
        $this.Check('NewGlobalRef')
        if ($ref -eq [IntPtr]::Zero) { throw 'Missing graphic reference' }
        return $ref
    }

    [Func[IntPtr,IntPtr,IntPtr,IntPtr,float]] $CallFloatMethodA
    [Func[IntPtr,IntPtr,IntPtr,IntPtr,long]] $CallLongMethodA
    [IntPtr] $ActionId
    [IntPtr] $IndexId
    [IntPtr] $CountId
    [IntPtr] $PointerId
    [IntPtr] $XId
    [IntPtr] $YId
    [IntPtr] $TimeId
    [IntPtr] $WidthId
    [IntPtr] $HeightId
    [IntPtr] $KeyAction
    [IntPtr] $MetaState

    [ControlDeck] $Deck
    [bool] $ShowControls
    [IntPtr] $RawX
    [IntPtr] $RawY

    [void] FloatProperty([IntPtr] $View,[string] $Method,[float] $Value) {
        $this.Set($View,$Method,'(F)V',[IntPtr]::new([BitConverter]::SingleToInt32Bits($Value)))
    }

    [void] AddControl([IntPtr] $Parent,[IntPtr] $View) {
        $this.Set($View,'setOnTouchListener','(Landroid/view/View$OnTouchListener;)V',$this.Peer)
        $this.FloatProperty($View,'setPivotX',0.0)
        $this.FloatProperty($View,'setPivotY',0.0)
        $this.FloatProperty($View,'setAlpha',0.90)
        $this.Pad($View,0,0)
        $cl = $this.GetObjectClass.Invoke($this.Env,$Parent)
        $this.Check('FrameLayout')
        $method = $this.Lookup($cl,'addView','(Landroid/view/View;II)V')
        $arg = [Runtime.InteropServices.Marshal]::AllocHGlobal(24)
        try {
            [Runtime.InteropServices.Marshal]::WriteIntPtr($arg,$View)
            [Runtime.InteropServices.Marshal]::WriteInt64($arg,8,[long]($this.Deck.Unit*1.82))
            [Runtime.InteropServices.Marshal]::WriteInt64($arg,16,[long]$this.Deck.Unit)
            $this.CallVoidMethodA.Invoke($this.Env,$Parent,$method,$arg)
            $this.Check('add control')
        }
        finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($arg) }
    }

    [void] Position([IntPtr] $View,[int] $Id) {
        $scale = [float]$this.Deck.Scale($Id)
        $this.FloatProperty($View,'setScaleX',$scale)
        $this.FloatProperty($View,'setScaleY',$scale)
        $this.FloatProperty($View,'setTranslationX',[float]$this.Deck.X($Id))
        $this.FloatProperty($View,'setTranslationY',[float]$this.Deck.Y($Id))
    }

    [void] ArrangeControls() {
        $frame = $this.Child(30)
        $sizeX = $this.ReadInt($frame,$this.WidthId)
        $sizeY = $this.ReadInt($frame,$this.HeightId)
        if ($sizeX -lt 1 -or $sizeY -lt 1) { $this.RequestFrame(); return }
        $this.Deck.Width = $sizeX
        $this.Deck.Height = $sizeY
        for ($i=1;$i*4 -lt $this.Deck.Data.Length;$i++) {
            $this.Position($this.Child(100+$i),$i)
        }
    }

    [void] EditControls([bool] $Reset) {
        if ($Reset) { $this.Deck.Reset(); $this.ArrangeControls() }
        else { $this.Deck.Editing = !$this.Deck.Editing }
        $this.Deck.Selected = 0
        $label = 'Edit controls'
        $hint = 'Drag the surface or use the controls'
        if ($this.Deck.Editing) {
            $label = 'Done'
            $hint = 'Drag to move. Tap to resize.'
        }
        elseif (!$this.Deck.Save()) { $hint = 'Layout applies until restart' }
        $this.Label($this.Child(22),'setText',$label)
        $this.Label($this.Child(23),'setText',$hint)
    }

    [byte] ControlTouch([IntPtr] $View,[IntPtr] $EventRef,[int] $Action) {
        $type = $this.GetObjectClass.Invoke($this.Env,$View)
        $this.Check('control')
        $id = $this.ReadInt($View,$this.Lookup($type,'getId','()I'))-100
        if ($id -le 0 -or $id*4 -ge $this.Deck.Data.Length) { return 0 }
        if ($this.IsSameObject.Invoke($this.Env,$View,$this.Child(100+$id)) -eq 0) { return 0 }
        $mask = 1 -shl $id
        if ($this.Deck.Editing) {
            $x = $this.CallFloatMethodA.Invoke($this.Env,$EventRef,$this.RawX,[IntPtr]::Zero)
            $this.Check('raw X')
            $y = $this.CallFloatMethodA.Invoke($this.Env,$EventRef,$this.RawY,[IntPtr]::Zero)
            $this.Check('raw Y')
            $this.Deck.Edit($id,$Action,$x,$y)
            $this.Position($View,$id)
        }
        elseif ($Action -eq 0) {
            $this.Deck.Held = $this.Deck.Held -bor $mask
            $this.Set($View,'setPressed','(Z)V',[IntPtr]::new(1))
            $this.App.Input.Invoke($id)
            $this.RequestFrame()
        }
        elseif (($Action -eq 1 -or $Action -eq 3) -and ($this.Deck.Held -band $mask)) {
            $this.Deck.Held = $this.Deck.Held -band (-bnot $mask)
            $this.Set($View,'setPressed','(Z)V',[IntPtr]::Zero)
            $this.App.Input.Invoke(-$id)
            $this.RequestFrame()
        }
        return 1
    }

    [void] ConnectInput([IntPtr] $ImageClass) {
        $motion = $this.PlatformClass('android/view/MotionEvent')
        $this.RawX = $this.Lookup($motion,'getRawX','()F')
        $this.RawY = $this.Lookup($motion,'getRawY','()F')
        $this.ActionId = $this.Lookup($motion,'getActionMasked','()I')
        $this.IndexId = $this.Lookup($motion,'getActionIndex','()I')
        $this.CountId = $this.Lookup($motion,'getPointerCount','()I')
        $this.PointerId = $this.Lookup($motion,'getPointerId','(I)I')
        $this.XId = $this.Lookup($motion,'getX','(I)F')
        $this.YId = $this.Lookup($motion,'getY','(I)F')
        $this.TimeId = $this.Lookup($motion,'getEventTime','()J')
        $this.WidthId = $this.Lookup($ImageClass,'getWidth','()I')
        $this.HeightId = $this.Lookup($ImageClass,'getHeight','()I')
        $keyClass = $this.PlatformClass('android/view/KeyEvent')
        $this.KeyAction = $this.Lookup($keyClass,'getAction','()I')
        $this.MetaState = $this.Lookup($keyClass,'getMetaState','()I')
        $this.Set($this.Image,'setOnTouchListener','(Landroid/view/View$OnTouchListener;)V',$this.Peer)
        $this.Set($this.Image,'setOnKeyListener','(Landroid/view/View$OnKeyListener;)V',$this.Peer)
        $this.Set($this.Image,'setFocusableInTouchMode','(Z)V',[IntPtr]::new(1))
        $focus = $this.Lookup($ImageClass,'requestFocus','()Z')
        [void]$this.CallBooleanMethodA.Invoke($this.Env,$this.Image,$focus,[IntPtr]::Zero)
        $this.Check('requestFocus')
    }

    [bool] Accept([IntPtr] $Sender,[IntPtr] $View) {
        return $this.Image -ne [IntPtr]::Zero -and $this.App.Running -and
            $this.IsSameObject.Invoke($this.Env,$Sender,$this.Peer) -ne 0 -and
            $this.IsSameObject.Invoke($this.Env,$View,$this.Image) -ne 0
    }

    static [byte] KeyEvent([IntPtr] $ThreadEnv,[IntPtr] $Sender,[IntPtr] $View,[int] $Code,[IntPtr] $EventRef) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Env -ne $ThreadEnv) { return 0 }
        try {
            if (!$panel.Accept($Sender,$View)) { return 0 }
            $action = $panel.ReadInt($EventRef,$panel.KeyAction)
            $meta = $panel.ReadInt($EventRef,$panel.MetaState)
            if (!$panel.App.Key.Invoke($Code,$action,$meta)) { return 0 }
            $panel.RequestFrame()
            return 1
        }
        catch { $panel.Log.Invoke('Pixel key failed ' + $_.Exception.Message); return 0 }
    }

    [int] ReadInt([IntPtr] $Receiver,[IntPtr] $Method) {
        $result = $this.CallIntMethodA.Invoke($this.Env,$Receiver,$Method,[IntPtr]::Zero)
        $this.Check('input')
        return $result
    }

    static [byte] Touch([IntPtr] $ThreadEnv,[IntPtr] $Sender,[IntPtr] $View,[IntPtr] $EventRef) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Env -ne $ThreadEnv) { return 0 }
        try {
            if ($panel.Image -eq [IntPtr]::Zero -or !$panel.App.Running) { return 0 }
            if ($panel.IsSameObject.Invoke($ThreadEnv,$Sender,$panel.Peer) -eq 0) { return 0 }
            $action = $panel.ReadInt($EventRef,$panel.ActionId)
            if ($action -eq 0) {
                $panel.Set($panel.Child(30),'requestDisallowInterceptTouchEvent','(Z)V',[IntPtr]::new(1))
            }
            if ($panel.IsSameObject.Invoke($ThreadEnv,$View,$panel.Image) -eq 0) {
                return $panel.ControlTouch($View,$EventRef,$action)
            }
            if ($panel.Deck.Editing) { return 1 }
            $index = $panel.ReadInt($EventRef,$panel.IndexId)
            $count = $panel.ReadInt($EventRef,$panel.CountId)
            $time = $panel.CallLongMethodA.Invoke($ThreadEnv,$EventRef,$panel.TimeId,[IntPtr]::Zero)
            $panel.Check('getEventTime')
            $vw = $panel.ReadInt($View,$panel.WidthId)
            $vh = $panel.ReadInt($View,$panel.HeightId)
            if ($vw -le 0 -or $vh -le 0) { return 0 }
            $session = $panel.App
            # Mirror ImageView FIT_CENTER. Each move contains all live pointers.
            $scale = [Math]::Min([double]$vw/$session.Width,[double]$vh/$session.Height)
            $left = ($vw-$session.Width*$scale)*0.5
            $top = ($vh-$session.Height*$scale)*0.5
            $arg = [IntPtr]::Add($panel.FrameArgs,64)
            if ($action -eq 3) { $session.Pointer.Invoke(3,-1,0.0,0.0,$time) }
            else {
                for ($i=0;$i -lt $count;$i++) {
                    if ($action -ne 2 -and $index -ne $i) { continue }
                    [Runtime.InteropServices.Marshal]::WriteInt64($arg,[long]$i)
                    $id = $panel.CallIntMethodA.Invoke($ThreadEnv,$EventRef,$panel.PointerId,$arg)
                    $panel.Check('getPointerId')
                    $x = $panel.CallFloatMethodA.Invoke($ThreadEnv,$EventRef,$panel.XId,$arg)
                    $panel.Check('getX')
                    $y = $panel.CallFloatMethodA.Invoke($ThreadEnv,$EventRef,$panel.YId,$arg)
                    $panel.Check('getY')
                    $session.Pointer.Invoke($action,$id,($x-$left)/$scale,($y-$top)/$scale,$time)
                }
            }
            $panel.RequestFrame()
            return 1
        }
        catch { $panel.Log.Invoke('Pixel touch failed ' + $_.Exception.Message); return 0 }
    }

    [void] AttachImage([IntPtr] $Parent) {
        $this.App.Attach(512,512)
        $w = $this.App.Width
        $h = $this.App.Height
        $this.FrameArgs = [Runtime.InteropServices.Marshal]::AllocHGlobal(72)
        $argsPtr = $this.FrameArgs
        $this.Image = $this.Keep($this.Widget('android/widget/ImageView'))
        $imageClass = $this.GetObjectClass.Invoke($this.Env,$this.Image)
        $this.Check('ImageView')
        $this.ConnectInput($imageClass)
        $this.Schedule = $this.Lookup($imageClass,'postOnAnimation','(Ljava/lang/Runnable;)V')
        $this.Cancel = $this.Lookup($imageClass,'removeCallbacks','(Ljava/lang/Runnable;)Z')
        $this.Redraw = $this.Lookup($imageClass,'invalidate','()V')
        $config = $this.PlatformClass('android/graphics/Bitmap$Config')
        $field = $this.Member($config,'ARGB_8888','Landroid/graphics/Bitmap$Config;',2)
        $argb = $this.GetStaticObjectField.Invoke($this.Env,$config,$field)
        $this.Check('ARGB_8888')
        $type = $this.PlatformClass('android/graphics/Bitmap')
        $create = $this.Member($type,'createBitmap','(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;',1)
        $this.UpdatePixels = $this.Lookup($type,'setPixels','([IIIIIII)V')
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,0,[long]$w)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,8,[long]$h)
        [Runtime.InteropServices.Marshal]::WriteIntPtr($argsPtr,16,$argb)
        $local = $this.CallStaticObjectMethodA.Invoke($this.Env,$type,$create,$argsPtr)
        $this.Check('createBitmap')
        $this.Bitmap = $this.Keep($local)
        $arrayRef = $this.NewIntArray.Invoke($this.Env,$w*$h)
        $this.Check('NewIntArray')
        $this.Colors = $this.Keep($arrayRef)
        # A single stable jvalue block for setPixels and the Runnable.
        [Runtime.InteropServices.Marshal]::WriteIntPtr($argsPtr,0,$this.Colors)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,8,0L)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,16,[long]$w)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,24,0L)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,32,0L)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,40,[long]$w)
        [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,48,[long]$h)
        [Runtime.InteropServices.Marshal]::WriteIntPtr($argsPtr,56,$this.Peer)
        $this.Set($this.Image,'setAdjustViewBounds','(Z)V',[IntPtr]::new(1))
        $this.Set($this.Image,'setImageBitmap','(Landroid/graphics/Bitmap;)V',$this.Bitmap)
        $this.Set($Parent,'addView','(Landroid/view/View;)V',$this.Image)
    }

    [void] RequestFrame() {
        if ($this.Queued -or !$this.App.Running -or $this.Image -eq [IntPtr]::Zero) { return }
        $this.CallVoidMethodA.Invoke($this.Env,$this.Image,$this.Schedule,[IntPtr]::Add($this.FrameArgs,56))
        $this.Check('postOnAnimation')
        $this.Queued = $true
    }

    [void] Pause() {
        $this.App.Running = $false
        $this.App.Pointer.Invoke(3,-1,0.0,0.0,0L)
        if ($null -ne $this.Deck) {
            for ($i=1;$i*4 -lt $this.Deck.Data.Length;$i++) {
                if ($this.Deck.Held -band (1 -shl $i)) { $this.App.Input.Invoke(-$i) }
            }
            $this.Deck.Held = 0
            $this.Deck.Selected = 0
            if ($this.Deck.Changed -and !$this.Deck.Save()) { $this.Log.Invoke('Control layout save failed') }
        }
        $this.App.Last = 0
        if ($this.Queued) {
            $this.Queued = $false
            [void]$this.CallBooleanMethodA.Invoke($this.Env,$this.Image,$this.Cancel,[IntPtr]::Add($this.FrameArgs,56))
            $this.Check('removeCallbacks')
        }
    }

    [void] ReleaseImage() {
        try { $this.Pause() }
        finally {
            if ($this.Colors -ne [IntPtr]::Zero) { $this.DeleteGlobalRef.Invoke($this.Env,$this.Colors) }
            if ($this.Bitmap -ne [IntPtr]::Zero) { $this.DeleteGlobalRef.Invoke($this.Env,$this.Bitmap) }
            if ($this.Image -ne [IntPtr]::Zero) { $this.DeleteGlobalRef.Invoke($this.Env,$this.Image) }
            $this.Colors = [IntPtr]::Zero
            $this.Bitmap = [IntPtr]::Zero
            $this.Image = [IntPtr]::Zero
            [Runtime.InteropServices.Marshal]::FreeHGlobal($this.FrameArgs)
            $this.FrameArgs = [IntPtr]::Zero
            $this.App.Detach()
        }
    }

    static [void] Tick([IntPtr] $ThreadEnv,[IntPtr] $Sender) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Env -ne $ThreadEnv -or !$panel.Queued) { return }
        try {
            if ($panel.IsSameObject.Invoke($ThreadEnv,$Sender,$panel.Peer) -eq 0) { return }
            $panel.Queued = $false
            $session = $panel.App
            if (!$session.Running) { return }
            if ($panel.Deck.Width -eq 0) { $panel.ArrangeControls() }
            $more = $session.Draw([Diagnostics.Stopwatch]::GetTimestamp())
            $pin = [Runtime.InteropServices.GCHandle]::Alloc($session.Pixels,[Runtime.InteropServices.GCHandleType]::Pinned)
            try { $panel.SetIntArrayRegion.Invoke($ThreadEnv,$panel.Colors,0,$session.Pixels.Length,$pin.AddrOfPinnedObject()) }
            finally { $pin.Free() }
            $panel.Check('SetIntArrayRegion')
            $panel.CallVoidMethodA.Invoke($ThreadEnv,$panel.Bitmap,$panel.UpdatePixels,$panel.FrameArgs)
            $panel.Check('setPixels')
            $panel.CallVoidMethodA.Invoke($ThreadEnv,$panel.Image,$panel.Redraw,[IntPtr]::Zero)
            $panel.Check('invalidate')
            if ($more) { $panel.RequestFrame() }
            else { $panel.Report('PIXELS idle at frame ' + $session.Count.ToString()) }
        }
        catch { $panel.Log.Invoke('Pixel frame failed ' + $_.Exception.Message) }
    }

    [void] PresentApp() {
        $labels = $this.App.Labels.Invoke()
        $dialogRef = $this.Widget('android/app/Dialog')
        $this.Set($dialogRef,'setCancelable','(Z)V',[IntPtr]::Zero)
        $scroll = $this.Widget('android/widget/ScrollView')
        $list = $this.Widget('android/widget/LinearLayout')
        $this.Set($list,'setOrientation','(I)V',[IntPtr]::new(1))
        $this.Heading($list,10,$labels[0],26.0)
        $count = 0
        if ($this.ShowControls) {
            $count = $labels.Length-1
            $this.Heading($list,23,'Drag the surface or use the controls',14.0)
        }
        $frame = $this.Widget('android/widget/FrameLayout')
        $this.Set($frame,'setId','(I)V',[IntPtr]::new(30))
        $body = $this.Widget('android/widget/LinearLayout')
        $this.Set($body,'setOrientation','(I)V',[IntPtr]::new(1))
        $this.AttachImage($body)
        $this.Deck = [ControlDeck]::new()
        $layoutKey = $this.App.Frame.Method.Module.ModuleVersionId.ToString()
        $this.Deck.Open($this.Workspace.Settings.Path+'.'+$layoutKey+'.controls',$count)
        $this.Deck.Unit = [int]($this.LineHeight*1.7)
        $reserve = $this.Widget('android/view/View')
        $room = [int]([Math]::Ceiling($count/3.0)*$this.Deck.Unit*1.25)
        $this.Set($reserve,'setMinimumHeight','(I)V',[IntPtr]::new($room))
        $this.Set($body,'addView','(Landroid/view/View;)V',$reserve)
        $this.Set($frame,'addView','(Landroid/view/View;)V',$body)
        for ($i=1;$i -le $count;$i++) {
            $this.AddRow($frame,100+$i,$labels[$i],$false)
        }
        $this.Set($list,'addView','(Landroid/view/View;)V',$frame)
        if ($count -gt 0) {
            $this.AddRow($list,25,'Hide controls',$false)
            $this.AddRow($list,22,'Edit controls',$false)
            $this.AddRow($list,24,'Reset layout',$false)
        }
        elseif ($labels.Length -gt 1) {
            $this.AddRow($list,25,'Show controls',$false)
        }
        $this.AddRow($list,26,'Open in tab',$false)
        $this.AddRow($list,21,'Workspace',$false)
        $this.Set($scroll,'addView','(Landroid/view/View;)V',$list)
        $this.Set($dialogRef,'setContentView','(Landroid/view/View;)V',$scroll)
        $this.Dialog = $this.Keep($dialogRef)
        $this.Label($this.Dialog,'setTitle','Pwsh workspace')
        $this.Set($dialogRef,'show','()V',[IntPtr]::Zero)
        $this.Expand($dialogRef)
        $this.RequestFrame()
        $this.Report('PIXELS attached')
    }

    [void] Check([string] $Step) {
        if ($this.ExceptionCheck.Invoke($this.Env) -ne 0) {
            $this.ExceptionClear.Invoke($this.Env)
            throw [InvalidOperationException]::new($Step)
        }
    }

    [IntPtr] Lookup([IntPtr] $ClassRef, [string] $Name, [string] $Signature) {
        return $this.Member($ClassRef,$Name,$Signature,0)
    }

    [IntPtr] Member([IntPtr] $ClassRef,[string] $Name,[string] $Signature,[int] $Kind) {
        $n = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Name)
        try {
            $s = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Signature)
            try {
                $resolver = $this.GetMethodID
                if ($Kind -eq 1) { $resolver = $this.GetStaticMethodID }
                if ($Kind -eq 2) { $resolver = $this.GetStaticFieldID }
                $id = $resolver.Invoke($this.Env,$ClassRef,$n,$s)
                $this.Check($Name)
                return $id
            }
            finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($s) }
        }
        finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($n) }
    }

    [IntPtr] Widget([string] $Name) {
        $p = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Name)
        try {
            $cl = $this.FindClass.Invoke($this.Env,$p)
            $this.Check($Name)
            if ($Name -eq 'android/graphics/drawable/GradientDrawable') {
                $empty = $this.Lookup($cl,'<init>','()V')
                $drawable = $this.NewObjectA.Invoke($this.Env,$cl,$empty,[IntPtr]::Zero)
                $this.Check($Name)
                return $drawable
            }
            $id = $this.Lookup($cl,'<init>','(Landroid/content/Context;)V')
            $arg = [Runtime.InteropServices.Marshal]::AllocHGlobal(8)
            try {
                [Runtime.InteropServices.Marshal]::WriteIntPtr($arg,$this.Peer)
                $view = $this.NewObjectA.Invoke($this.Env,$cl,$id,$arg)
                $this.Check($Name)
                return $view
            }
            finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($arg) }
        }
        finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($p) }
    }

    [void] Set([IntPtr] $View, [string] $Name, [string] $Signature, [IntPtr] $Value) {
        $cl = $this.GetObjectClass.Invoke($this.Env,$View)
        $this.Check($Name)
        $id = $this.Lookup($cl,$Name,$Signature)
        $arg = [Runtime.InteropServices.Marshal]::AllocHGlobal(8)
        try {
            [Runtime.InteropServices.Marshal]::WriteIntPtr($arg,$Value)
            $this.CallVoidMethodA.Invoke($this.Env,$View,$id,$arg)
            $this.Check($Name)
        }
        finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($arg) }
    }

    # Fixed ASCII labels only. Document text requires JNI NewString.
    [void] Label([IntPtr] $View,[string] $Name,[string] $Text) {
        $p = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Text)
        try {
            $label = $this.NewStringUTF.Invoke($this.Env,$p)
            $this.Check('NewStringUTF')
            $this.Set($View,$Name,'(Ljava/lang/CharSequence;)V',$label)
        }
        finally { [Runtime.InteropServices.Marshal]::FreeCoTaskMem($p) }
    }

    # Resolve child views from the retained dialog, never retain local handles
    # between callbacks. Their text and accessibility state stay in Android.
    [IntPtr] Child([int] $Id) {
        $cl = $this.GetObjectClass.Invoke($this.Env,$this.Dialog)
        $this.Check('Dialog')
        $method = $this.Lookup($cl,'findViewById','(I)Landroid/view/View;')
        $argsPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal(8)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,[long]$Id)
            $childView = $this.CallObjectMethodA.Invoke($this.Env,$this.Dialog,$method,$argsPtr)
            $this.Check('findViewById')
            if ($childView -eq [IntPtr]::Zero) { throw 'Missing settings view' }
            return $childView
        }
        finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($argsPtr) }
    }

    [void] SizeText([IntPtr] $View, [float] $Sp) {
        $this.Set($View,'setTextSize','(F)V',[IntPtr]::new([BitConverter]::SingleToInt32Bits($Sp)))
    }

    [void] Pad([IntPtr] $View,[int] $Horizontal,[int] $Vertical) {
        $cl = $this.GetObjectClass.Invoke($this.Env,$View)
        $this.Check('View padding')
        $method = $this.Lookup($cl,'setPadding','(IIII)V')
        $argsPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal(32)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,0,[long]$Horizontal)
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,8,[long]$Vertical)
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,16,[long]$Horizontal)
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,24,[long]$Vertical)
            $this.CallVoidMethodA.Invoke($this.Env,$View,$method,$argsPtr)
            $this.Check('setPadding')
        }
        finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($argsPtr) }
    }

    [void] Pair([IntPtr] $View,[string] $Name,[int] $X,[int] $Y) {
        $cl = $this.GetObjectClass.Invoke($this.Env,$View)
        $this.Check($Name)
        $method = $this.Lookup($cl,$Name,'(II)V')
        $argsPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal(16)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,0,[long]$X)
            [Runtime.InteropServices.Marshal]::WriteInt64($argsPtr,8,[long]$Y)
            $this.CallVoidMethodA.Invoke($this.Env,$View,$method,$argsPtr)
            $this.Check($Name)
        }
        finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($argsPtr) }
    }

    [IntPtr] Shape([int] $Color,[float] $Radius,[int] $Width,[int] $Height) {
        $shapeRef = $this.Widget('android/graphics/drawable/GradientDrawable')
        $this.Set($shapeRef,'setColor','(I)V',[IntPtr]::new($Color))
        $this.Set($shapeRef,'setCornerRadius','(F)V',[IntPtr]::new([BitConverter]::SingleToInt32Bits($Radius)))
        if ($Height -gt 0) { $this.Pair($shapeRef,'setSize',$Width,$Height) }
        return $shapeRef
    }

    [void] Background([IntPtr] $View,[int] $Color) {
        $shapeRef = $this.Shape($Color,[float]($this.LineHeight * 0.22),0,0)
        $this.Set($View,'setBackground','(Landroid/graphics/drawable/Drawable;)V',$shapeRef)
    }

    [void] SwitchStyle([IntPtr] $View,[int] $Id) {
        # The console's 0.86 x 0.44 track, using Android's switch input
        # and accessibility semantics. Reuse the same state palette.
        $prefs = $this.Workspace.Settings
        $unit = $this.LineHeight * 1.54
        $height = [int]($unit * 0.44)
        $trackRef = $this.Shape($prefs.Track($Id),[float]$height,[int]($unit * 0.86),$height)
        $thumbRef = $this.Shape($prefs.Thumb($Id),[float]$height,$height,$height)
        $this.Set($View,'setTrackDrawable','(Landroid/graphics/drawable/Drawable;)V',$trackRef)
        $this.Set($View,'setThumbDrawable','(Landroid/graphics/drawable/Drawable;)V',$thumbRef)
    }

    [void] Expand([IntPtr] $DialogRef) {
        $cl = $this.GetObjectClass.Invoke($this.Env,$DialogRef)
        $this.Check('Dialog window')
        $method = $this.Lookup($cl,'getWindow','()Landroid/view/Window;')
        $win = $this.CallObjectMethodA.Invoke($this.Env,$DialogRef,$method,[IntPtr]::Zero)
        $this.Check('getWindow')
        if ($win -eq [IntPtr]::Zero) { throw 'No dialog window' }
        $bg = $this.Shape($this.Workspace.Settings.PageColor,0.0,0,0)
        $this.Set($win,'setBackgroundDrawable','(Landroid/graphics/drawable/Drawable;)V',$bg)
        $this.Pair($win,'setLayout',-1,-1)
    }

    [int] $LineHeight

    [void] Heading([IntPtr] $Parent,[int] $Id,[string] $Text,[float] $Sp) {
        $view = $this.Widget('android/widget/TextView')
        $this.Set($view,'setId','(I)V',[IntPtr]::new($Id))
        $this.SizeText($view,$Sp)
        $this.Label($view,'setText',$Text)
        $prefs = $this.Workspace.Settings
        if ($Id -eq 10) {
            $cl = $this.GetObjectClass.Invoke($this.Env,$view)
            $this.Check('TextView')
            $method = $this.Lookup($cl,'getLineHeight','()I')
            $this.LineHeight = $this.CallIntMethodA.Invoke($this.Env,$view,$method,[IntPtr]::Zero)
            $this.Check('getLineHeight')
            $inset = [int]($this.LineHeight * 0.68)
            $this.Pad($Parent,$inset,$inset)
            $this.Set($view,'setTextColor','(I)V',[IntPtr]::new($prefs.LabelColor))
            $this.Set($view,'setAccessibilityHeading','(Z)V',[IntPtr]::new(1))
        }
        elseif ($Id -eq 11) {
            $this.Background($view,0xff0c0c0c)
            $this.Set($view,'setTextColor','(I)V',[IntPtr]::new(-4007186))
            $this.Pad($view,[int]($this.LineHeight * 0.48),[int]($this.LineHeight * 0.38))
        }
        else {
            $color = $prefs.HintColor
            if ($Id -eq 12) { $color = $prefs.AccentColor }
            $this.Set($view,'setTextColor','(I)V',[IntPtr]::new($color))
            $this.Pad($view,0,[int]($this.LineHeight * 0.25))
        }
        $this.Set($Parent,'addView','(Landroid/view/View;)V',$view)
    }

    [void] AddRow([IntPtr] $Parent,[int] $Id,[string] $Text,[bool] $Checked) {
        $kind = 'android/widget/Button'
        if ($Id -le 4) { $kind = 'android/widget/Switch' }
        $view = $this.Widget($kind)
        $this.Label($view,'setText',$Text)
        $this.Set($view,'setId','(I)V',[IntPtr]::new($Id))
        $prefs = $this.Workspace.Settings
        $this.SizeText($view,15.0)
        $this.Background($view,$prefs.CardColor)
        $this.Set($view,'setTextColor','(I)V',[IntPtr]::new($prefs.LabelColor))
        $this.Set($view,'setMinimumHeight','(I)V',[IntPtr]::new([int]($this.LineHeight * 1.70)))
        if ($Id -le 4) {
            $this.Pad($view,[int]($this.LineHeight * 0.5),0)
            $this.Set($view,'setSwitchPadding','(I)V',[IntPtr]::new([int]($this.LineHeight * 0.35)))
            $this.Set($view,'setTrackTintList','(Landroid/content/res/ColorStateList;)V',[IntPtr]::Zero)
            $this.Set($view,'setThumbTintList','(Landroid/content/res/ColorStateList;)V',[IntPtr]::Zero)
            $this.Set($view,'setSplitTrack','(Z)V',[IntPtr]::Zero)
            $this.SwitchStyle($view,$Id)
        }
        else {
            $this.Set($view,'setAllCaps','(Z)V',[IntPtr]::Zero)
            if ($Id -eq 5 -or $Id -eq 7) {
                if ($Id -eq 5) { $this.Label($view,'setContentDescription','Decrease text size') }
                else { $this.Label($view,'setContentDescription','Increase text size') }
                $this.SizeText($view,21.0)
                $this.Set($view,'setMinWidth','(I)V',[IntPtr]::new([int]($this.LineHeight * 2.45)))
            }
            if ($Id -eq 8) {
                $this.Background($view,$prefs.AccentColor)
                $this.Set($view,'setTextColor','(I)V',[IntPtr]::new(-15987700))
            }
        }
        if ($Checked) { $this.Set($view,'setChecked','(Z)V',[IntPtr]::new(1)) }
        $this.Set($view,'setOnClickListener','(Landroid/view/View$OnClickListener;)V',$this.Peer)
        if ($Id -ge 101) {
            $this.AddControl($Parent,$view)
        }
        else { $this.Set($Parent,'addView','(Landroid/view/View;)V',$view) }
    }

    [void] Show() {
        $prefs = $this.Workspace.Settings
        $dialogRef = $this.Widget('android/app/Dialog')
        $this.Set($dialogRef,'setCancelable','(Z)V',[IntPtr]::Zero)
        $scroll = $this.Widget('android/widget/ScrollView')
        $list = $this.Widget('android/widget/LinearLayout')
        $this.Set($list,'setOrientation','(I)V',[IntPtr]::new(1))
        $this.Set($list,'setBackgroundColor','(I)V',[IntPtr]::new($prefs.PageColor))
        $this.Heading($list,10,'Settings',26.0)
        $gap = [int]($this.LineHeight * 0.12)
        $separator = $this.Shape($prefs.PageColor,0.0,$gap,$gap)
        $this.Set($list,'setDividerDrawable','(Landroid/graphics/drawable/Drawable;)V',$separator)
        $this.Set($list,'setShowDividers','(I)V',[IntPtr]::new(2))
        $this.Heading($list,13,$prefs.Sections[0],15.0)
        $this.Heading($list,12,$prefs.Labels[0],14.0)
        $this.Heading($list,11,'PS> Get-Date',16.0)
        $sizes = $this.Widget('android/widget/LinearLayout')
        $this.Set($sizes,'setGravity','(I)V',[IntPtr]::new(17))
        $this.Background($sizes,$prefs.CardColor)
        $this.AddRow($sizes,5,'-',$false)
        $this.AddRow($sizes,6,'Reset',$false)
        $this.AddRow($sizes,7,'+',$false)
        $this.Set($list,'addView','(Landroid/view/View;)V',$sizes)
        for ($i=1; $i -lt $prefs.Labels.Length; $i++) {
            if ($i -eq 2) { $this.Heading($list,14,$prefs.Sections[1],15.0) }
            $this.AddRow($list,$i,$prefs.Labels[$i],$prefs.Enabled($i))
        }
        if ($null -ne $this.App) {
            $titles = $this.App.Labels.Invoke()
            $this.AddRow($list,20,$titles[0],$false)
        }
        $this.AddRow($list,27,'All settings',$false)
        $this.AddRow($list,8,'Open PowerShell',$false)
        $this.AddRow($list,9,'Close',$false)
        $this.Set($scroll,'addView','(Landroid/view/View;)V',$list)
        $this.Set($dialogRef,'setContentView','(Landroid/view/View;)V',$scroll)
        $this.Dialog = $this.NewGlobalRef.Invoke($this.Env,$dialogRef)
        $this.Check('NewGlobalRef')
        $this.Title()
        $this.Set($dialogRef,'show','()V',[IntPtr]::Zero)
        $this.Expand($dialogRef)
        $this.Report('WORKSPACE Settings ready')
    }

    [void] Title() {
        $prefs = $this.Workspace.Settings
        $text = 'Settings   ' + $prefs.Zoom.ToString() + '%'
        if ($prefs.Warning) { $text = $prefs.Warning }
        $this.Label($this.Dialog,'setTitle',$text)
        $status = $prefs.Labels[0] + '   ' + $prefs.Zoom.ToString() + '%'
        if ($prefs.Warning) { $status = $status + '   ' + $prefs.Warning }
        $this.Label($this.Child(12),'setText',$status)
        $this.SizeText($this.Child(11),[float](16.0 * $prefs.Zoom / 100.0))
    }

    [void] Dismiss() {
        if ($this.FrameArgs -ne [IntPtr]::Zero) { $this.ReleaseImage() }
        if ($this.Dialog -eq [IntPtr]::Zero) { return }
        try { $this.Set($this.Dialog,'dismiss','()V',[IntPtr]::Zero) }
        finally {
            $this.DeleteGlobalRef.Invoke($this.Env,$this.Dialog)
            $this.Dialog = [IntPtr]::Zero
        }
    }
}
