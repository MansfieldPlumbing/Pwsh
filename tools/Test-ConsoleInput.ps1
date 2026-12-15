# Run in an isolated pwsh process, as the Android host uses global handlers.
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot/../modules/ConsoleSession.psm1"
$source="$PSScriptRoot/../modules/Start-Console.ps1"
if (!(Test-Path $source)) { $source="$PSScriptRoot/../scripts/console/Start-Console.ps1" }
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
if ($errors) { throw $errors[0] }
function Register-InputHandler($Handle) { $script:inputHandler=$Handle }
function Request-WindowDraw {}
function Stop-LooperTimer {}
function Hide-WorkspaceKeyboard {}
function Add-CanvasText {}
function Add-CanvasRoundRect {}
function Add-CanvasCircle {}
function Send-PwshPty($Pty,$Text) { $Pty.Log += $Text }
foreach ($statement in $ast.EndBlock.Statements) {
    if (($statement -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $statement.Name -in 'global:Switch-ConsoleTab','global:Update-TabFocus','global:Show-WorkspaceSettings',
        'global:Invoke-SettingsAction','global:Get-SettingsHit') -or $statement.Extent.Text.StartsWith('Register-InputHandler ')) {
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}
$global:G=@{}
$global:ConsoleTabs=New-ConsoleTabs
$tabs=$global:ConsoleTabs
$global:ConsoleLayout=@{Left=0;Top=100}
function Arrange-Bar {
    $tabs.Arrange(1200,100)
    $global:ConsoleBar=@{Top=0;Gear=1200;Tab=$tabs.Active;Busy=$tabs.Active.Busy()}
}
function Touch($action,$x,$y=50,$count=1) {
    if (!(& $inputHandler @{Type='motion';X=$x;Y=$y;Action=$action;Pointers=$count})) { throw 'Unexpected touch fallthrough' }
}
function Key($code,$meta) {
    if (!(& $inputHandler @{Type='key';Action=0;KeyCode=$code;MetaState=$meta})) { throw 'Unexpected key fallthrough' }
}
Add-ConsoleTab $tabs
$a=$tabs.Active
Add-ConsoleTab $tabs
$b=$tabs.Active
Arrange-Bar
Touch 0 60
Touch 2 800
if ($tabs.Items[0] -ne $a -or $global:TabPress.Gap -ne 2) { throw 'Premature move or wrong gap' }
Touch 3 800
if ($tabs.Active -ne $b -or $global:TabPress) { throw 'Cancel changed focus' }
Touch 0 60
Touch 2 800
Touch 1 800
if ($tabs.Active -ne $a -or $tabs.Items[1] -ne $a) { throw 'Drag failed' }
Arrange-Bar
Key 92 0x1001
if ($tabs.Items[0] -ne $a) { throw 'Keyboard reorder' }
Key 93 0x1000
if ($tabs.Active -ne $b) { throw 'Keyboard switch' }
$b.Session.Invocation=1
Arrange-Bar
Touch 0 810
$b.Session.Invocation=$null
Touch 1 810
if ($tabs.Items.Count -ne 2) { throw 'Command completion turned stop into close' }
Key 55 0x1000
Arrange-Bar
foreach ($width in 700,1600) {
    Show-WorkspaceSettings 1 0 100 $width 800 100
    $hit=$global:SettingsLayout.Where({$_.Command -eq 9})[0]
    Touch 0 ($hit.X+10) ($hit.Y+10)
    Touch 1 ($hit.X+10) ($hit.Y+10)
    if ($tabs.Settings.Category -ne 1) { throw 'Category activation' }
    Show-WorkspaceSettings 1 0 100 $width 800 100
    $toggle=$global:SettingsLayout.Where({$_.Command -eq 3})[0]
    Touch 0 ($toggle.X+10) ($toggle.Y+10)
    Touch 3 ($toggle.X+10) ($toggle.Y+10)
    if (!$tabs.Settings.Haptics) { throw 'Cancelled settings tap applied' }
    Key 21 0
}
Show-WorkspaceSettings 1 0 100 700 800 100
Touch 0 50 145
Touch 1 50 145
if ($tabs.Active -ne $b) { throw 'Back lost origin' }
foreach ($tab in $a,$b) {
    $tab.Model.StartTerminal()
    [void]$tab.Model.Terminal.Feed("`e[?1004h")
    $tab.Session.Invocation=1
    Add-Member -InputObject $tab -NotePropertyName Pty -NotePropertyValue @{Log=''}
}
Key 92 0x1000
Key 93 0x1001
if ($b.Pty.Log -cne "`e[O" -or $a.Pty.Log -cne "`e[I") { throw 'Incorrect focus stream' }
'PASS host tab drag, cancellation, keyboard move, stop race, compact and wide Settings, PTY focus'
