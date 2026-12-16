# Exercise the same tab collection and command timer as the Android host.
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/../modules/Console.psm1"
Import-Module "$PSScriptRoot/../modules/ConsoleSession.psm1"
$tabs = New-ConsoleTabs
$geometry = $tabs.GetType()
if ($geometry::DistanceSquared(1.5,-2.0,4.5,2.0) -ne 25.0 -or
    $geometry::DistanceSquared(1.5,-2.0,1.5,-2.0) -ne 0.0 -or
    $geometry::PinchSize(12,3,2) -ne 27.0 -or $geometry::PinchSize(12,1,2) -ne 3.0) {
    throw 'Two-finger geometry changed'
}
$strip = New-ConsoleTabs
Add-ConsoleTab $strip
$firstTab = $strip.Active
$firstTab.Model.EditorInsert('keep')
Add-ConsoleTab $strip
$secondTab = $strip.Active
$strip.OpenSettings()
$strip.Arrange(2400,135)
if ($strip.DropIndex($strip.Width/2-1) -ne 0 -or $strip.DropIndex($strip.Width/2) -ne 1) { throw 'Midpoint gap' }
if (!$strip.MoveTab($strip.Settings.Id,0) -or !$strip.Close() -or $strip.Active -ne $secondTab) { throw 'Settings origin lost after move' }
if (!$strip.MoveTab($firstTab.Id,2) -or $strip.Items[1] -ne $firstTab -or $strip.Active.Model.GetEditorText() -cne 'keep') { throw 'Reorder lost state' }
if ($strip.MoveTab(-1,0) -or $strip.MoveTab($firstTab.Id,3) -or $strip.Active -ne $firstTab) { throw 'Stale drop' }
$strip.OpenSettings()
$strip.Select($secondTab)
$strip.OpenSettings()
if (!$strip.Close() -or $strip.Active -ne $secondTab) { throw 'Settings reused old origin' }
'PASS stable tab move, midpoint gaps, stale drops and Settings return'
function Wait-ConsoleTabs {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ((Receive-ConsoleTabs $tabs)) {
        if ($clock.Elapsed.TotalSeconds -gt 15) { throw 'Workers failed to drain' }
        Start-Sleep -Milliseconds 15
    }
}
try {
    Add-ConsoleTab $tabs
    $a = $tabs.Active
    if ($a.Id -ne 1 -or $a.Caption -cne 'PowerShell 1') { throw 'First tab identity changed' }
    if (!$tabs.Layout(1080,2412,0,110,0,943) -or $tabs.ContentWidth -ne 1080 -or
        $tabs.ContentHeight -ne 1224 -or $tabs.ContentTop -ne 245 -or $tabs.MenuWidth -ne 135) {
        throw 'Keyboard viewport geometry changed'
    }
    if ($tabs.Layout(1080,2412,0,110,0,2302)) { throw 'Empty content area admitted' }
    if ($a.Session.Runspace) { throw 'Opening an empty tab started a PowerShell worker.' }
    $a.Model.EditorInsert('draft')
    Add-ConsoleTab $tabs -ProfilePath 'profile-path'
    $b = $tabs.Active
    Start-ConsoleSubmission $a.Session -Text '$n=41; function Test-FirstTab {}; function Test-FirstTabOther {}' -Width 80
    Start-ConsoleSubmission $b.Session -Text '$n=88' -Width 80
    if ($tabs.Close()) { throw 'Closed a busy tab' }
    Wait-ConsoleTabs
    if (!$a.Attention -or $b.Attention) { throw 'Only background completion should notify' }
    if ($a.Session.Runspace.SessionStateProxy.GetVariable('n') -ne 41 -or
        $b.Session.Runspace.SessionStateProxy.GetVariable('n') -ne 88 -or
        $b.Session.Runspace.SessionStateProxy.GetVariable('PROFILE') -ne 'profile-path') { throw 'Worker state leaked' }
    $tabs.Cycle(1)
    if ($a.Attention) { throw 'Keyboard focus did not acknowledge completion' }
    if ($tabs.Active -ne $a -or $a.Model.Submit() -cne 'draft' -or $b.Model.GetEditorText()) { throw 'Draft lost' }
    'PASS concurrent workers, wraparound, profile path and draft'
    $a.Model.EditorInsert('Test-FirstT')
    if ((Invoke-ConsoleSessionCompletion $a.Session $a.Model) -ne 2) { throw 'Missing completions' }
    $b.Model.EditorInsert($a.Model.GetEditorText())
    if (Invoke-ConsoleSessionCompletion $b.Session $b.Model) { throw 'Completion leaked' }
    'PASS identical input has independent completion state'
    $tabs.Cycle(-1)
    Add-ConsoleTab $tabs
    $tabs.Arrange(1080,135)
    $a.Attention = $true
    if (!$tabs.HasAttention(0,$tabs.First) -or $tabs.HasAttention($tabs.First,3)) { throw 'Overflow attention' }
    if ($tabs.First -ne 1 -or $tabs.Visible -ne 2 -or $tabs.Hit(135) -ne $b -or
        $tabs.Hit(810) -or $tabs.Hit(134) -or $tabs.Hit(809) -ne $tabs.Active) { throw 'Touch bounds' }
    $tabs.Arrange(945,135)
    if ($tabs.Visible -lt 2 -or !$tabs.Hit($tabs.Start+1) -or
        $tabs.Hit($tabs.Start+2*$tabs.Width-1) -ne $tabs.Active) { throw 'Portrait overflow concealed neighbors' }
    $tabs.Arrange(2412,135)
    if ($tabs.First -or $tabs.Hit(1) -ne $a -or $tabs.Visible -ne 3) { throw 'Landscape layout' }
    'PASS direct touch, overflow, exclusive edges and rotation'
    if (-not $tabs.Close() -or $tabs.Active -ne $b) { throw 'Previous focus lost' }
    if (-not $tabs.Close() -or $b.Session.Runspace -or $tabs.Active -ne $a -or $tabs.Close()) { throw 'Close failed' }
    'PASS previous focus, worker disposal and last tab retained'
    Start-ConsoleSubmission $a.Session -Text '$n++' -Width 80
    $tabs.OpenSettings()
    $tabs.OpenSettings()
    Wait-ConsoleTabs
    if (!$a.Attention) { throw 'Settings hid a background completion' }
    if ($tabs.Items.Count -ne 2 -or $tabs.Active -ne $tabs.Settings -or
        $a.Session.Runspace.SessionStateProxy.GetVariable('n') -ne 42) { throw 'Background submission lost' }
    $tabs.Select($a)
    if ($a.Attention) { throw 'Direct selection did not acknowledge completion' }
    if ($tabs.Close()) { throw 'Closed last console behind settings' }
    $tabs.OpenSettings()
    if (!$tabs.Close() -or $tabs.Active -ne $a) { throw 'Settings close lost focus' }
    'PASS singleton graphical tab, worker drain, last console and focus'
    $file = [IO.Path]::GetTempFileName()
    try {
        $prefs = $tabs.Settings
        $prefs.Load($file)
        if (!$prefs.Warning) { throw 'Empty preference file accepted' }
        [IO.File]::WriteAllBytes($file,[byte[]]@(1,125,1,1,1))
        $prefs.Load($file)
        if ($prefs.Zoom -ne 125 -or $prefs.Ime) { throw 'Legacy preference migration failed' }
        $prefs.Ime = $true
        $prefs.Zoom = 130
        $prefs.Highlight = $false
        $prefs.Haptics = $false
        $prefs.Save()
        $reloaded = (New-ConsoleTabs).Settings
        $reloaded.Load($file)
        if (!$reloaded.Ime -or $reloaded.Zoom -ne 130 -or $reloaded.Highlight -or $reloaded.Haptics -or !$reloaded.Sound -or
            $reloaded.Warning) { throw 'Preferences changed on reload' }
        [IO.File]::WriteAllBytes($file,[byte[]]@(1,120,1,2,0))
        $reloaded.Load($file)
        if (!$reloaded.Warning -or $reloaded.Zoom -ne 130) { throw 'Invalid state partially applied' }
        [IO.File]::WriteAllBytes($file,[byte[]]@(2,110,1,0,1,1))
        $reloaded.Load($file)
        if (!$reloaded.Ime -or $reloaded.Zoom -ne 110 -or $reloaded.Sound -or !$reloaded.Indicators) { throw 'v2 migration' }
        foreach ($command in 11,12,13,22) { $reloaded.Change($command) }
        $next = New-ConsoleTabs
        $next.Settings.Load($file)
        if (!$next.Settings.Compact -or !$next.Settings.Adjacent -or $next.Settings.Indicators -or
            $next.Settings.ColorIndex -ne 2 -or $next.Settings.AccentColor -ne 0xff6ee7b7) { throw 'Card preferences' }
        Add-ConsoleTab $next
        $origin = $next.Active
        Add-ConsoleTab $next
        $next.Select($origin)
        Add-ConsoleTab $next
        $next.Arrange(1080,135)
        if ($next.Active -ne $next.Items[1] -or $next.Button -ne 108) { throw 'Tab preferences ignored' }
        [IO.File]::WriteAllBytes($file,[byte[]]@(3,180,1,1,0,1,4,0,0,0))
        $next.Settings.Load($file)
        if (!$next.Settings.Warning -or $next.Settings.Zoom -ne 110 -or $next.Settings.ColorIndex -ne 2) { throw 'Invalid accent partially applied' }
        'PASS v1/v2 migration, v3 round trip, compact and adjacent tabs, atomic validation'
    }
    finally { [IO.File]::Delete($file) }

    $model = New-ConsoleModel 40 20
    [void]$model.Compose((New-ConsoleFrame $model))
    if (!$model.HitsPrompt(300,65,600,40,120) -or $model.HitsPrompt(300,81,600,40,120) -or
        $model.HitsPrompt(1,65,600,40,120)) { throw 'Prompt capsule bounds' }
    $model.Write('Output', ("line`n"*35))
    $model.Scroll(-10)
    [void]$model.Compose((New-ConsoleFrame $model))
    if ($model.HitsPrompt(300,780,600,40,120)) { throw 'Prompt hit through scrollback' }
    'PASS prompt capsule and offscreen exclusion'

    $root = [IO.Directory]::CreateTempSubdirectory().FullName
    $appDir = [IO.Directory]::CreateDirectory([IO.Path]::Combine($root,'Apps'))
    $appFile = [IO.Path]::Combine($appDir.FullName,'My App.ps1')
    $other = [IO.Path]::Combine($appDir.FullName,'Ignored.txt')
    try {
        [IO.File]::WriteAllText($appFile,'$n=73; "Local app"')
        [IO.File]::WriteAllText($other,'')
        $files = $tabs.Apps($root)
        if ($files.Length -ne 1 -or $files[0].FullName -ne $appFile) { throw 'App discovery' }
        Add-ConsoleTab $tabs -Script $files[0]
        Wait-ConsoleTabs
        if ($tabs.Active.Caption -ne 'My App' -or $tabs.Active.Session.Runspace.SessionStateProxy.GetVariable('n') -ne 73 -or
            $a.Session.Runspace.SessionStateProxy.GetVariable('n') -ne 42) { throw 'Script app isolation' }
        [void]$tabs.Close()
        [IO.File]::Delete($appFile)
        try { Add-ConsoleTab $tabs -Script $files[0]; throw 'Removed app launched' }
        catch { if ($_.Exception.Message -ne 'App is unavailable. Reopen the menu.') { throw } }
        $canvas = [IO.Path]::Combine($appDir.FullName,'Drawing.canvas.ps1')
        try {
            [IO.File]::WriteAllText($canvas,'@{State=@{N=0}; Draw={param($s) $s.N++}; Input={ $true }}')
            Add-ConsoleTab $tabs -Script ([IO.FileInfo]::new($canvas))
            $view = $tabs.Active
            & $view.App.Draw $view.App.State
            if ($view.Caption -ne 'Drawing' -or $view.Session -or $view.Busy() -or $view.App.State.N -ne 1) {
                throw 'Canvas tab should handle drawing without a worker.'
            }
            [void]$tabs.Close()
        }
        finally { [IO.File]::Delete($canvas) }
        'PASS private Canvas tab activation without a worker'
        'PASS script app discovery, explicit launch, isolation and removal'
    }
    finally {
        [IO.File]::Delete($appFile)
        [IO.File]::Delete($other)
        $appDir.Delete()
        [IO.Directory]::Delete($root)
    }
}
finally {
    foreach ($tab in $tabs.Items) { $tab.Close() }
    Wait-ConsoleTabs
}
