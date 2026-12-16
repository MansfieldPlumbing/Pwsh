using module ./Console.psm1
using module ./Workspace.psm1

class ConsoleTab : WorkspaceTab {
    [ConsoleModel] $Model
    [hashtable] $Session
    [string] $ProfileMarker
    [string] $ProfileId = 'PowerShell'
    [IO.FileInfo] $Script
    [bool] Busy() { return $null -ne $this.Session.Invocation }
    [void] Close() { Close-ConsoleSession $this.Session }
}

class CanvasTab : WorkspaceTab {
    [hashtable] $App
    [string] $Failure
    [void] Close() {
        if ($this.App.Pixel) {
            $this.App.Pixel.Pointer.Invoke(3,-1,0,0,0)
            $this.App.Pixel.Detach()
            Remove-CanvasPixels $this.App.State.Buffer
        }
    }
}

function Open-PixelTab([ConsoleTabs] $Tabs) {
    $session=$Tabs.Pixel
    if (!$session) { throw 'No packaged pixel application' }
    foreach ($item in $Tabs.Items) {
        if ($item -is [CanvasTab] -and $item.App.Pixel -eq $session) { $Tabs.Select($item); return }
    }
    $view=[CanvasTab]::new()
    $view.Caption=$session.Labels.Invoke()[0]
    $view.App=@{
        Pixel=$session
        State=@{Session=$session;Buffer=@{};Scale=0.0;Animating=$false;Down=$false}
        Draw={
            param($state,$canvas,$width,$height)
            $side=[Math]::Min([double]$width,[double]$height)
            $state.Scale=$side/$state.Session.Width
            $state.Left=($width-$side)*0.5
            $state.Top=($height-$side)*0.5
            $state.Animating=$state.Session.Draw([Diagnostics.Stopwatch]::GetTimestamp())
            Move-CanvasOrigin $canvas $state.Left $state.Top
            Add-CanvasPixels $canvas $state.Buffer $state.Session.Pixels $state.Session.Width $state.Scale
        }
        Input={
            param($state,$event,$x,$y)
            if ($event.Type -eq 'key') { return $state.Session.Key.Invoke($event.KeyCode,$event.Action,$event.MetaState) }
            if ($state.Scale -le 0) { return $false }
            $action=$event.Action
            if ($event.Pointers -gt 1) { $action=3 }
            $px=($x-$state.Left)/$state.Scale
            $py=($y-$state.Top)/$state.Scale
            if ($action -eq 0) {
                $state.Down=$px -ge 0 -and $py -ge 0 -and $px -lt $state.Session.Width -and $py -lt $state.Session.Height
            }
            if (!$state.Down -or $action -notin 0,1,2,3) { return $false }
            $state.Session.Pointer.Invoke($action,0,$px,$py,[Environment]::TickCount64)
            if ($action -in 1,3) { $state.Down=$false }
            return $true
        }
    }
    $session.Attach(512,512)
    $Tabs.Add($view)
}

class TerminalTab : WorkspaceTab {
    [string] $ProfileId
    [ConsoleModel] $Model
    [hashtable] $Pty
    [bool] Busy() { return !$this.Pty.Exited }
    [void] Close() { Stop-PwshPty $this.Pty }
}

function Receive-ConsoleTabs([ConsoleTabs] $Tabs) {
    $pending = $false
    foreach ($tab in $Tabs.Items) {
        if ($tab -isnot [ConsoleTab] -or -not $tab.Busy()) { continue }
        if (Receive-ConsoleSubmission $tab.Session $tab.Model) {
            $tab.Attention = $tab -ne $Tabs.Active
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

function New-ConsoleTabs([string] $Directory) {
    if ($Directory) { return [ConsoleTabs]::Open($Directory) }
    return [ConsoleTabs]::new()
}

function Add-TerminalTab {
    param([ConsoleTabs] $Tabs, [string] $Name, [string[]] $ArgumentList = @())
    $tab = [TerminalTab]::new()
    $tab.Caption = $Name
    $tab.ProfileId = "pty/$Name"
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

Export-ModuleMember -Function Open-PixelTab, New-ConsoleTabs, Receive-ConsoleTabs, Add-TerminalTab, Add-ConsoleTab, New-ConsoleSession, Close-ConsoleSession, Invoke-ConsoleSessionCompletion,
    Start-ConsoleSubmission, Stop-ConsoleSubmission, Receive-ConsoleSubmission
