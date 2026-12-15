# Exercise the same tab collection and command timer as the Android host.
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/../modules/Console.psm1"
Import-Module "$PSScriptRoot/../modules/ConsoleSession.psm1"
$tabs = New-ConsoleTabs
function Wait-ConsoleTabs {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($tabs.Drain()) {
        if ($clock.Elapsed.TotalSeconds -gt 15) { throw 'Workers failed to drain' }
        Start-Sleep -Milliseconds 15
    }
}
try {
    Add-ConsoleTab $tabs
    $a = $tabs.Active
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
        $prefs.Zoom = 130
        $prefs.Highlight = $false
        $prefs.Haptics = $false
        $prefs.Save()
        $reloaded = (New-ConsoleTabs).Settings
        $reloaded.Load($file)
        if ($reloaded.Zoom -ne 130 -or $reloaded.Highlight -or $reloaded.Haptics -or !$reloaded.Sound -or
            $reloaded.Warning) { throw 'Preferences changed on reload' }
        [IO.File]::WriteAllBytes($file,[byte[]]@(1,120,1,2,0))
        $reloaded.Load($file)
        if (!$reloaded.Warning -or $reloaded.Zoom -ne 130) { throw 'Invalid state partially applied' }
        'PASS preference roundtrip and rejection of malformed state'
    }
    finally { [IO.File]::Delete($file) }
}
finally {
    foreach ($tab in $tabs.Items) { $tab.Close() }
    Wait-ConsoleTabs
}
