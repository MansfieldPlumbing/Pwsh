class WorkspaceTab {
    [int] $Id
    [string] $Caption
    [bool] $Attention
    [int] $Accent
    [bool] Busy() { return $false }
    [void] Close() {}
}

class SettingsTab : WorkspaceTab {
    [int] $Zoom = 100
    [bool] $Highlight = $true
    [bool] $Sound = $true
    [bool] $Haptics = $true
    [bool] $Ime
    [string] $Path
    [string] $Warning

    SettingsTab() { $this.Caption = 'Settings' }

    [void] Load([string] $File) {
        $this.Path = $File
        if (![IO.File]::Exists($File)) { return }
        try {
            $bytes = [IO.File]::ReadAllBytes($File)
            $legacy = $bytes.Length -eq 5 -and $bytes[0] -eq 1
            $current = $bytes.Length -eq 6 -and $bytes[0] -eq 2 -and $bytes[5] -le 1
            if ((!$legacy -and !$current) -or $bytes[1] -lt 60 -or $bytes[1] -gt 180 -or
                $bytes[2] -gt 1 -or $bytes[3] -gt 1 -or $bytes[4] -gt 1) { throw 'Invalid preferences' }
            $this.Zoom = $bytes[1]
            $this.Highlight = $bytes[2]
            $this.Sound = $bytes[3]
            $this.Haptics = $bytes[4]
            $this.Ime = $current -and $bytes[5]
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
            default { throw [ArgumentOutOfRangeException]::new('Command') }
        }
        $this.Save()
    }

    [void] Save() {
        try {
            $temp = $this.Path + '.tmp'
            [IO.File]::WriteAllBytes($temp, [byte[]]@(2,$this.Zoom,$this.Highlight,$this.Sound,$this.Haptics,$this.Ime))
            [IO.File]::Move($temp,$this.Path,$true)
            $this.Warning = ''
        }
        catch { $this.Warning = 'Changes apply until restart' }
    }
}

class TabStrip {
    [Collections.Generic.List[WorkspaceTab]] $Items = [Collections.Generic.List[WorkspaceTab]]::new()
    [WorkspaceTab] $Active
    hidden [int] $NextId = 1
    [int] $First
    [int] $Visible
    [float] $Width
    [float] $Button
    [float] $Start

    [void] Add([WorkspaceTab] $Tab) {
        if ($this.Items.Contains($Tab)) { throw 'Tab already open.' }
        $Tab.Id = $this.NextId++
        $this.Items.Add($Tab)
        $this.Select($Tab)
    }

    [void] Select([WorkspaceTab] $Tab) {
        if (!$this.Items.Contains($Tab)) { throw 'Tab is not open.' }
        $this.Active = $Tab
        $Tab.Attention = $false
    }

    [bool] HasAttention([int] $From, [int] $Until) {
        for ($i=$From; $i -lt $Until; $i++) {
            if ($this.Items[$i].Attention) { return $true }
        }
        return $false
    }

    [void] Arrange([float] $Available, [float] $Height) {
        $this.Button = [Math]::Min($Height, $Available / 6.0)
        $count = $this.Items.Count
        $slots = [int][Math]::Floor(($Available - $this.Button) / (2.9 * $this.Button))
        $this.Start = 0
        if ($count -gt $slots) {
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
        $this.Select($this.Items[[Math]::Max(0, $index - 1)])
        return $true
    }

}

class ConsoleTabs : TabStrip {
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

    [void] OpenSettings() {
        if ($this.Items.Contains($this.Settings)) { $this.Select($this.Settings) }
        else { $this.Add($this.Settings) }
    }

    [bool] CanClose() {
        return $this.Items.Count -gt 1 -and ([object]::ReferenceEquals($this.Active, $this.Settings) -or
            $this.Items.Count -gt 2 -or !$this.Items.Contains($this.Settings))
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
        $this.Activity = $NativeActivity
        $this.Env = [Runtime.InteropServices.Marshal]::ReadIntPtr($NativeActivity,16)
        $this.Peer = [Runtime.InteropServices.Marshal]::ReadIntPtr($NativeActivity,24)
        $this.Workspace = [ConsoleTabs]$Initial
        [AndroidSettings]::Current = $this
        if ($this.PushLocalFrame.Invoke($this.Env,160) -lt 0) { $this.Check('PushLocalFrame'); throw 'Local frame unavailable' }
        try { $this.Show() }
        finally { [void]$this.PopLocalFrame.Invoke($this.Env,[IntPtr]::Zero) }
    }

    static [void] Event([IntPtr] $Owner,[IntPtr] $Value,[int] $Slot) {
        $panel = [AndroidSettings]::Current
        if ($null -eq $panel -or $panel.Activity -ne $Owner) { return }
        try {
            if ($Slot -eq 7) { $panel.Window = $Value }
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
            if ($command -eq 8) {
                $panel.Report('WORKSPACE requested PowerShell')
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
                $panel.Title()
                $panel.Report('WORKSPACE Settings changed')
            }
        }
        catch { $panel.Log.Invoke('Settings click failed ' + $_.Exception.Message) }
    }

    [Func[IntPtr,IntPtr,IntPtr,byte]] $IsSameObject

    [void] Check([string] $Step) {
        if ($this.ExceptionCheck.Invoke($this.Env) -ne 0) {
            $this.ExceptionClear.Invoke($this.Env)
            throw [InvalidOperationException]::new($Step)
        }
    }

    [IntPtr] Lookup([IntPtr] $ClassRef, [string] $Name, [string] $Signature) {
        $n = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Name)
        try {
            $s = [Runtime.InteropServices.Marshal]::StringToCoTaskMemUTF8($Signature)
            try {
                $id = $this.GetMethodID.Invoke($this.Env,$ClassRef,$n,$s)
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

    [void] AddRow([IntPtr] $Parent,[int] $Id,[string] $Text,[bool] $Checked) {
        $kind = 'android/widget/Button'
        if ($Id -le 4) { $kind = 'android/widget/Switch' }
        $view = $this.Widget($kind)
        $this.Label($view,'setText',$Text)
        $this.Set($view,'setId','(I)V',[IntPtr]::new($Id))
        $this.Set($view,'setMinimumHeight','(I)V',[IntPtr]::new(144))
        if ($Checked) { $this.Set($view,'setChecked','(Z)V',[IntPtr]::new(1)) }
        $this.Set($view,'setOnClickListener','(Landroid/view/View$OnClickListener;)V',$this.Peer)
        $this.Set($Parent,'addView','(Landroid/view/View;)V',$view)
    }

    [void] Show() {
        $prefs = $this.Workspace.Settings
        $dialogRef = $this.Widget('android/app/Dialog')
        $this.Set($dialogRef,'setCancelable','(Z)V',[IntPtr]::Zero)
        $scroll = $this.Widget('android/widget/ScrollView')
        $list = $this.Widget('android/widget/LinearLayout')
        $this.Set($list,'setOrientation','(I)V',[IntPtr]::new(1))
        $this.AddRow($list,1,'Syntax highlighting',$prefs.Highlight)
        $this.AddRow($list,2,'Scroll boundary sound',$prefs.Sound)
        $this.AddRow($list,3,'Touch vibration',$prefs.Haptics)
        $this.AddRow($list,4,'IME composition',$prefs.Ime)
        $this.AddRow($list,5,'Smaller text',$false)
        $this.AddRow($list,6,'Reset text size',$false)
        $this.AddRow($list,7,'Larger text',$false)
        $this.AddRow($list,8,'Open PowerShell',$false)
        $this.AddRow($list,9,'Close',$false)
        $this.Set($scroll,'addView','(Landroid/view/View;)V',$list)
        $this.Set($dialogRef,'setContentView','(Landroid/view/View;)V',$scroll)
        $this.Dialog = $this.NewGlobalRef.Invoke($this.Env,$dialogRef)
        $this.Check('NewGlobalRef')
        $this.Title()
        $this.Set($dialogRef,'show','()V',[IntPtr]::Zero)
        $this.Report('WORKSPACE Settings ready')
    }

    [void] Title() {
        $prefs = $this.Workspace.Settings
        $text = 'Settings   ' + $prefs.Zoom.ToString() + '%'
        if ($prefs.Warning) { $text = $prefs.Warning }
        $this.Label($this.Dialog,'setTitle',$text)
    }

    [void] Dismiss() {
        if ($this.Dialog -eq [IntPtr]::Zero) { return }
        try { $this.Set($this.Dialog,'dismiss','()V',[IntPtr]::Zero) }
        finally {
            $this.DeleteGlobalRef.Invoke($this.Env,$this.Dialog)
            $this.Dialog = [IntPtr]::Zero
        }
    }
}
