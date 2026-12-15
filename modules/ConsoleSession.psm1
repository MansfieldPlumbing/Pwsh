using module ./Console.psm1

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

class ConsoleTab : WorkspaceTab {
    [ConsoleModel] $Model
    [hashtable] $Session
    [string] $ProfileMarker
    [IO.FileInfo] $Script
    [bool] Busy() { return $null -ne $this.Session.Invocation }
    [void] Close() { Close-ConsoleSession $this.Session }
}

class CanvasTab : WorkspaceTab {
    [hashtable] $App
    [string] $Failure
}

class TerminalTab : WorkspaceTab {
    [ConsoleModel] $Model
    [hashtable] $Pty
    [bool] Busy() { return !$this.Pty.Exited }
    [void] Close() { Stop-PwshPty $this.Pty }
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
        return $this.Items.Count -gt 1 -and ($this.Active -eq $this.Settings -or
            $this.Items.Count -gt 2 -or !$this.Items.Contains($this.Settings))
    }

    [bool] Drain() {
        $pending = $false
        foreach ($tab in $this.Items) {
            if ($tab -isnot [ConsoleTab] -or -not $tab.Busy()) { continue }
            if (Receive-ConsoleSubmission $tab.Session $tab.Model) {
                $tab.Attention = $tab -ne $this.Active
                $tab.Model.SetPrompt('PS> ')
                if ($tab.ProfileMarker) {
                    [IO.File]::Delete($tab.ProfileMarker)
                    $tab.ProfileMarker = $null
                }
            }
            else { $pending = $true }
        }
        return $pending
    }
}

function New-ConsoleTabs { [ConsoleTabs]::new() }

function Add-TerminalTab {
    param([ConsoleTabs] $Tabs, [string] $Name, [string[]] $ArgumentList = @())
    $tab = [TerminalTab]::new()
    $tab.Caption = $Name
    $tab.Model = New-ConsoleModel 80 24
    $tab.Model.StartTerminal()
    $tab.Pty = Start-PwshPty -Name $Name -ArgumentList $ArgumentList -Columns 80 -Rows 24
    try { $Tabs.Add($tab) }
    catch { $tab.Close(); throw }
}

function Add-ConsoleTab {
    param([ConsoleTabs] $Tabs, [hashtable] $Options = @{}, [string] $ProfilePath, [IO.FileInfo] $Script)
    if ($Script) {
        $Script.Refresh()
        if (!$Script.Exists -or $Script.LinkTarget -or $Script.Directory.LinkTarget -or $Script.Extension -cne '.ps1') {
            throw 'App is unavailable. Reopen the menu.'
        }
    }
    if ($Script -and $Script.Name.EndsWith('.canvas.ps1',[StringComparison]::Ordinal)) {
        $view = [CanvasTab]::new()
        $view.Caption = $Script.Name.Substring(0,$Script.Name.Length-11)
        $view.App = & $Script.FullName
        if ($view.App.Draw -isnot [scriptblock] -or $view.App.Input -isnot [scriptblock]) {
            throw 'Canvas apps must provide Draw and Input handlers.'
        }
        $Tabs.Add($view)
        return
    }
    $tab = [ConsoleTab]::new()
    $cols = if ($Tabs.Active -is [ConsoleTab]) { $Tabs.Active.Model.GetCols() } else { 80 }
    $tab.Model = New-ConsoleModel $cols 24
    $tab.Session = @{ Options=$Options; ProfilePath=$ProfilePath; Closing=$false; Invocation=$null }
    try {
        if ($Script) {
            $tab.Script = $Script
            $tab.Caption = [IO.Path]::GetFileNameWithoutExtension($Script.Name)
            $tab.Model.SetPrompt('Running> ')
            Start-ConsoleSubmission $tab.Session -ProfilePath $Script.FullName -Width $cols
        }
        $Tabs.Add($tab)
        if (!$Script) { $tab.Caption = "PowerShell $($tab.Id)" }
    }
    catch { Close-ConsoleSession $tab.Session; throw }
}

# The UI owns the model. The worker owns PowerShell execution and writes to
# PowerShell's synchronized output buffers. Only the UI drains them.
# Empty PowerShell tabs can be edited and closed before a provider is needed.
function Initialize-ConsoleWorker($Session) {
    if ($Session.Runspace) { return }
    if ($Session.Closing) { throw 'The console session is closed.' }
    $options = $Session.Options
    $worker = New-ConsoleSession @options
    try {
        if ($Session.ProfilePath) { $worker.Runspace.SessionStateProxy.SetVariable('PROFILE',$Session.ProfilePath) }
        foreach ($key in $worker.Keys) { $Session[$key] = $worker[$key] }
    }
    catch { Close-ConsoleSession $worker; throw }
}

function New-ConsoleSession {
    param([string] $NativeModulePath, [hashtable] $NativeBindings)
    $state = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    $runspace = [runspacefactory]::CreateRunspace($state)
    $runspace.ThreadOptions = 'ReuseThread'
    try {
        $runspace.Open()
        # Android loads these assemblies from its mapped store by identity.
        $assemblies = [Reflection.Assembly[]]@(
            [Reflection.Assembly]::Load('Microsoft.PowerShell.Commands.Management')
            [Reflection.Assembly]::Load('Microsoft.PowerShell.Commands.Utility')
            [Reflection.Assembly]::Load('Microsoft.PowerShell.Security')
        )
        $import = [powershell]::Create($runspace)
        try {
            [void]$import.AddCommand('Import-Module').AddParameter('Assembly', $assemblies).AddParameter('ErrorAction', 'Stop')
            [void]$import.Invoke()
            if ($NativeModulePath) {
                $import.Commands.Clear()
                [void]$import.AddCommand('Import-Module').AddParameter('Name', $NativeModulePath).
                    AddParameter('ArgumentList', [object[]]@($NativeBindings)).AddParameter('ErrorAction', 'Stop')
                [void]$import.Invoke()
            }
        }
        finally { $import.Dispose() }
        $formatter = $runspace.SessionStateProxy.InvokeCommand.GetCommand('Out-String', 'Cmdlet')
        if (-not $formatter) { throw 'The PowerShell session did not register Out-String.' }
    }
    catch { $runspace.Dispose(); throw }
    @{
        Runspace = $runspace; Formatter = $formatter; Invocation = $null; Result = $null; Output = $null; Stop = $null
        Closing = $false; Progress = [Collections.Generic.HashSet[int]]::new()
    }
}

function Close-ConsoleSession {
    param($Session)
    $Session.Closing = $true
    if ($Session.Invocation) {
        Stop-ConsoleSubmission $Session
        return
    }
    if ($Session.Runspace) {
        $Session.Runspace.Dispose()
        $Session.Runspace = $Session.Formatter = $null
    }
}

function Invoke-ConsoleSessionCompletion {
    param($Session, $Model, [switch] $Reverse)
    if ($Session.Closing -or $Session.Invocation) { return 0 }
    Initialize-ConsoleWorker $Session
    $pipeline = [powershell]::Create($Session.Runspace)
    try { Invoke-ConsoleCompletion $Model -Pipeline $pipeline -Reverse:$Reverse }
    finally { $pipeline.Dispose() }
}

function Start-ConsoleSubmission {
    param($Session, [string] $Text, [string] $ProfilePath, [int] $Width)
    if ($Session.Closing) { throw 'The console session is closed.' }
    if ($Session.Invocation) { throw 'A console command is already running.' }
    Initialize-ConsoleWorker $Session
    $pipeline = [powershell]::Create($Session.Runspace)
    try {
        if ($ProfilePath) {
            [void]$pipeline.AddCommand($ProfilePath, $false)
        }
        else {
            # Submit the source directly to the engine in the session's global scope.
            [void]$pipeline.AddScript($Text, $false)
        }
        [void]$pipeline.AddCommand($Session.Formatter).AddParameter('Stream').AddParameter('Width', [Math]::Max(2, $Width))
        $output = [Management.Automation.PSDataCollection[psobject]]::new()
        try { $result = $pipeline.BeginInvoke[psobject, psobject]($null, $output) }
        catch { $output.Dispose(); throw }
        $Session.Invocation = $pipeline
        $Session.Output = $output
        $Session.Result = $result
    }
    catch { $pipeline.Dispose(); throw }
}

function Stop-ConsoleSubmission {
    param($Session)
    if ($Session.Invocation -and -not $Session.Result.IsCompleted -and -not $Session.Stop) {
        $Session.Stop = $Session.Invocation.BeginStop($null, $null)
    }
}

function Receive-ConsoleSubmission {
    param($Session, $Model)
    $pipeline = $Session.Invocation
    if (-not $pipeline) { return $false }
    $finished = $Session.Result.IsCompleted -and (-not $Session.Stop -or $Session.Stop.IsCompleted)
    foreach ($line in $Session.Output.ReadAll()) {
        $Model.Write('Output', "$line`n")
    }
    foreach ($errorRecord in $pipeline.Streams.Error.ReadAll()) {
        $Model.Write('Error', "$errorRecord`n")
    }
    foreach ($stream in 'Warning', 'Verbose', 'Debug') {
        foreach ($record in $pipeline.Streams.$stream.ReadAll()) {
            $Model.Write($stream, "$($record.Message)`n")
        }
    }
    foreach ($record in $pipeline.Streams.Information.ReadAll()) {
        $Model.Write('Output', "$($record.MessageData)`n")
    }
    foreach ($record in $pipeline.Streams.Progress.ReadAll()) {
        $completed = $record.RecordType -eq 'Completed'
        $Model.WriteProgress($record.ActivityId, $record.Activity, $record.StatusDescription, $record.PercentComplete, $completed)
        if ($completed) { [void]$Session.Progress.Remove($record.ActivityId) }
        else { [void]$Session.Progress.Add($record.ActivityId) }
    }
    if (-not $finished) { return $false }
    try {
        if ($Session.Stop) { $pipeline.EndStop($Session.Stop) }
        [void]$pipeline.EndInvoke($Session.Result)
    }
    catch {
        if ($pipeline.InvocationStateInfo.State -eq 'Stopped') {
            $Model.Write('Warning', "Command cancelled.`n")
        }
        else {
            $reason = $pipeline.InvocationStateInfo.Reason
            $position = $reason.ErrorRecord.InvocationInfo.PositionMessage
            if ($position) { $Model.Write('Error', "$position`n") }
            $Model.Write('Error', "$($reason.Message)`n")
        }
    }
    finally {
        $pipeline.Dispose()
        $Session.Output.Dispose()
        $Session.Invocation = $Session.Result = $Session.Output = $Session.Stop = $null
        foreach ($id in $Session.Progress) { $Model.WriteProgress($id, '', '', 0, $true) }
        $Session.Progress.Clear()
        if ($Session.Closing) { Close-ConsoleSession $Session }
    }
    $true
}

Export-ModuleMember -Function New-ConsoleTabs, Add-TerminalTab, Add-ConsoleTab, New-ConsoleSession, Close-ConsoleSession, Invoke-ConsoleSessionCompletion,
    Start-ConsoleSubmission, Stop-ConsoleSubmission, Receive-ConsoleSubmission
