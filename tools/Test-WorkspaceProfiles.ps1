#requires -Version 7.7
# Run in a fresh process like the app's UI runspace.
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/../modules/Console.psm1"
Import-Module "$PSScriptRoot/../modules/ConsoleSession.psm1"
Import-Module "$PSScriptRoot/../modules/WorkspaceProfiles.psm1"
$root=[IO.Directory]::CreateTempSubdirectory('profile-test-')
$global:ConsoleTabs=New-ConsoleTabs
$global:ConsoleOptions=@{}
function Start-LooperTimer {}
$source=Join-Path $PSScriptRoot '../modules/Start-Console.ps1'
if (!(Test-Path $source)) { $source=Join-Path $PSScriptRoot '../scripts/console/Start-Console.ps1' }
$tree=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
$entry=$tree.EndBlock.Statements.Where({$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'global:Open-ConsoleTab'})
. ([scriptblock]::Create($entry[0].Extent.Text))
try {
    foreach ($name in 'Dev','Writing') {
        $dir=$root.CreateSubdirectory("Profiles/$name")
        [IO.File]::WriteAllText((Join-Path $dir.FullName 'Profile.ps1'),'$global:identity = $PROFILE')
    }
    $legacy=Join-Path $root.FullName Profile.ps1
    $global:Profiles=Get-WorkspaceProfiles $root.FullName $legacy @('tool')
    Set-ProfileChoice $Profiles Default Dev
    Set-ProfileChoice $Profiles Schemes 'One Half Dark'
    Set-ProfileChoice $Profiles Edit Writing
    Set-ProfileChoice $Profiles Syntax 'PowerPad Light'
    $global:Profiles=Get-WorkspaceProfiles $root.FullName $legacy @('tool')
    Open-ConsoleTab
    Open-ConsoleTab Writing
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while (Receive-ConsoleTabs $ConsoleTabs) {
        if ($timer.Elapsed.TotalSeconds -gt 15) { throw 'Profile timeout' }
        Start-Sleep -Milliseconds 15
    }
    if ($ConsoleTabs.Items[0].ProfileId -ne 'Dev' -or $ConsoleTabs.Active.ProfileId -ne 'Writing') {throw 'Profile resolution'}
    foreach ($tab in $ConsoleTabs.Items) {
        $path=$tab.Session.Runspace.SessionStateProxy.GetVariable('identity')
        if ($path -ne (Join-Path $root.FullName "Profiles/$($tab.ProfileId)/Profile.ps1") -or $tab.ProfileMarker) {throw "Startup failed $path"}
        if ((Get-ProfileChoice $Profiles $tab.ProfileId Schemes) -ne 'One Half Dark') {throw 'Palette inheritance'}
    }
    if ((Get-ProfileChoice $Profiles Dev Syntax) -eq (Get-ProfileChoice $Profiles Writing Syntax)) {throw 'Syntax override leaked'}
    Set-ConsoleScheme $Profiles.Schemes['Solarized Dark']
    if ((Resolve-ConsoleColor 0 0) -ne 0x002b36 -or (Resolve-ConsoleColor 1 1) -ne 0xdc322f) {throw 'Palette'}
    $echo=Format-ConsoleHighlight 'return 42' $Profiles.Syntax['PowerPad Dark']
    if (!$echo.Contains("`e[38;2;213;168;240m") -or (Resolve-ConsoleColor 1 1) -ne 0xdc322f) {throw 'Syntax/ANSI separation'}
    'PASS default resolution, isolated profile startup, persistence and independent syntax/ANSI colors'
}
finally {
    foreach ($tab in $ConsoleTabs.Items) { $tab.Close() }
    $root.Delete($true)
}
