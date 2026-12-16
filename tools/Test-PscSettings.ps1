#requires -Version 7.7
# Exercise the PSC controller without starting an Android runtime. Addresses
# passed to Marshal are real allocations. Java handles below are opaque tokens.
param([Parameter(Mandatory)][string] $AssemblyPath)
$ErrorActionPreference = 'Stop'
$assembly = [Reflection.Assembly]::LoadFrom($AssemblyPath)
$controller = $assembly.GetType('AndroidSettings',$true)
$tabs = $assembly.GetType('ConsoleTabs',$true)
foreach ($method in $controller.GetMethods([Reflection.BindingFlags]'DeclaredOnly,Public,Instance,Static')) {
    [Runtime.CompilerServices.RuntimeHelpers]::PrepareMethod($method.MethodHandle)
}
$marshal = [Runtime.InteropServices.Marshal]
$activity = $marshal::AllocHGlobal(32)
$table = $marshal::AllocHGlobal(128)
$root = [IO.Directory]::CreateTempSubdirectory('settings-receipt-')
$trace = [Collections.Generic.List[string]]::new()
try {
    $marshal::WriteIntPtr($activity,0,$table)
    $marshal::WriteIntPtr($activity,16,[IntPtr]11)
    $marshal::WriteIntPtr($activity,24,[IntPtr]12)
    foreach ($openConsole in $false,$true) {
        $trace.Clear()
        $marshal::WriteIntPtr($table,40,[IntPtr]22)
        $workspace = $tabs::Open($root.FullName)
        $panel = [Activator]::CreateInstance($controller)
        $panel.Log = {param($s) $trace.Add($s)}
        $panel.GetObjectClass = { [IntPtr]1 }
        $panel.FindClass = { [IntPtr]2 }
        $panel.NewGlobalRef = { $trace.Add('retain'); [IntPtr]3 }
        $panel.DeleteGlobalRef = { $trace.Add('release') }
        $panel.GetMethodID = {param($e,$c,$n,$s) $trace.Add($marshal::PtrToStringUTF8($n)); [IntPtr]4}
        $panel.NewObjectA = { [IntPtr]5 }
        $panel.NewStringUTF = {param($e,$v) $trace.Add($marshal::PtrToStringUTF8($v)); [IntPtr]6}
        $panel.CallObjectMethodA = {param($e,$v,$m,$argsPtr)
            if ($argsPtr -eq [IntPtr]::Zero) { return [IntPtr]7 }
            $marshal::ReadIntPtr($argsPtr)
        }
        $panel.ExceptionCheck = { [byte]0 }
        $panel.IsSameObject = {param($e,$a,$b) [byte]($a -eq $b)}
        $panel.PushLocalFrame = { $trace.Add('push'); 0 }
        $panel.PopLocalFrame = { $trace.Add('pop'); [IntPtr]::Zero }
        $panel.CallVoidMethodA = {}
        $panel.CallIntMethodA = {param($e,$v,$m,$a) $v.ToInt32()}
        $panel.Launch = {
            param($owner,$shared)
            if ($owner -eq $activity -and [object]::ReferenceEquals($workspace,$shared) -and
                $marshal::ReadIntPtr($table,40) -eq [IntPtr]::Zero) { $trace.Add('launch') }
            0x50575348
        }
        if (!$openConsole) {
            # Recreate before the old onDestroy arrives. Both presenters
            # run on the same UI thread and own distinct retained dialogs.
            $old=[Activator]::CreateInstance($controller)
            foreach ($field in $controller.GetFields()) {
                if (!$field.IsStatic -and [Delegate].IsAssignableFrom($field.FieldType)) {
                    $field.SetValue($old,$field.GetValue($panel))
                }
            }
            $old.Begin($activity,$workspace)
            $trace.Clear()
        }
        $panel.Begin($activity,$workspace)
        if (!$openConsole) {
            if ($old.Dialog -ne [IntPtr]::Zero -or $controller::Current -ne $panel -or !$trace.Contains('release')) {
                throw 'Overlapping activity retained a dialog'
            }
            $trace.RemoveRange(0,$trace.IndexOf('push'))
        }
        if ($trace[0] -ne 'push' -or $trace[-1] -ne 'pop' -or !$trace.Contains('show') -or
            $workspace.Items.Count -or $trace.Contains('launch')) { throw 'Settings startup' }
        if (!$trace.Contains('Text size   100%')) { throw 'Missing initial text size' }
        $prefs = $workspace.Settings
        foreach ($section in $prefs.Sections) {
            if (!$trace.Contains($section)) { throw "Missing section $section" }
        }
        foreach ($row in 1..4) {
            if (!$trace.Contains($prefs.Labels[$row])) { throw "Missing switch $row" }
            $expected = if ($prefs.Enabled($row)) { 0xff60cdff } else { 0xff686868 }
            if ($prefs.Track($row) -ne $expected) { throw "Switch palette $row" }
        }
        if (!$trace.Contains('setTrackDrawable') -or !$trace.Contains('setThumbDrawable')) {
            throw 'Missing switch shapes'
        }
        $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]7)
        if (!$trace.Contains('Text size   110%')) { throw 'Zoom not reflected in contents' }
        # Force a save error in a missing child directory. The dialog title
        # can be hidden, so the view itself needs to contain the warning.
        $originalPath = $workspace.Settings.Path
        $workspace.Settings.Path = Join-Path $root.FullName 'missing/workspace.prefs'
        $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]5)
        if (!$trace.Contains('Text size   100%   Changes apply until restart')) { throw 'Save failure hidden' }
        $workspace.Settings.Path = $originalPath
        $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]6)
        if ($workspace.Settings.Warning) { throw 'Successful save retained stale warning' }
        $controller::Event($activity,[IntPtr]42,7)
        $controller::Event($activity,[IntPtr]43,11)
        $controller::Event([IntPtr]44,[IntPtr]::Zero,10)
        if ($panel.Window -ne [IntPtr]42 -or $panel.Queue -ne [IntPtr]43) { throw 'Borrowed surface' }
        $controller::Event($activity,[IntPtr]42,10)
        $controller::Event($activity,[IntPtr]43,12)
        if ($panel.Window -ne [IntPtr]::Zero -or $panel.Queue -ne [IntPtr]::Zero) { throw 'Stale surface' }
        $controller::Click([IntPtr]11,[IntPtr]99,[IntPtr]4)
        if ($workspace.Settings.Ime -ne $openConsole) { throw 'Wrong peer or preferences not retained' }
        $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]4)
        if ($workspace.Settings.Ime -eq $openConsole -or $workspace.Settings.Warning) { throw 'Setting not applied' }
        if ($openConsole) { $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]8) }
        else {
            $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]9)
            if (!$trace.Contains('finish')) { throw 'Close failed' }
            $controller::Event($activity,[IntPtr]::Zero,5)
        }
        $controller::Click([IntPtr]11,[IntPtr]12,[IntPtr]8)
        if ($controller::Current -or $trace.Contains('launch') -ne $openConsole -or
            @($trace | Where-Object { $_ -eq 'release' }).Count -ne 1) { throw "Ownership failed $trace" }
    }
    'PASS compiled Settings first, preference reload, stale peer, surface lifetime, close and shared console activation'
}
finally {
    $controller::Current = $null
    $marshal::FreeHGlobal($activity)
    $marshal::FreeHGlobal($table)
    $root.Delete($true)
}
