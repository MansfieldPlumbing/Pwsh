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
