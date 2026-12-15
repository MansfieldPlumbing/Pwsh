# Exercise the shipped Android handler scriptblocks with host-side events.
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/../modules/Console.psm1"
Import-Module "$PSScriptRoot/../modules/ConsoleSession.psm1"
$source = Join-Path $PSScriptRoot '../scripts/console/Start-Console.ps1'
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
if ($errors) { throw $errors[0] }
$callbacks = @{}
function Register-LooperTimer($Name,$OnElapsed) { $callbacks[[string]$Name] = $OnElapsed }
function Register-InputHandler($Handle,$AfterInput) { $callbacks.Input = $Handle }
function Request-WindowDraw {}
function Start-LooperTimer($Name,$Milliseconds) {}
function Stop-LooperTimer($Name) {}
function Write-AndroidLog($Message) { throw $Message }
function Show-SoftKeyboard {}
function Hide-SoftKeyboard {}
function Open-AndroidEditor {}
function Close-AndroidEditor {}
function Read-AndroidEditor { $script:change }
function Get-SystemBarInsets([switch]$Keyboard) { @{Bottom=([int]$Keyboard.IsPresent * 500)} }
function Join-AndroidDeadKey { 'é' }
function Send-PwshPty($Pty,$Text) { $Pty.Input += $Text }
foreach ($statement in $ast.EndBlock.Statements) {
    if ($statement.Extent.Text -match '^(Register-InputHandler |Register-LooperTimer |function global:(Show-WorkspaceKeyboard|Hide-WorkspaceKeyboard|Open-AppMenu) )') {
        . ([scriptblock]::Create($statement.Extent.Text.Replace('function global:','function ')))
    }
}
$global:ConsoleTabs = New-ConsoleTabs
$global:G = @{}
$global:WorkspaceTools = @('codex')
try {
    Add-ConsoleTab $global:ConsoleTabs
    $tab = $global:ConsoleTabs.Active
    $model = $tab.Model
    Open-AppMenu
    if ($global:AppMenu.Files[0] -ne 'codex') { throw 'Packaged tool missing.' }
    $global:AppMenu = $null
    $global:ConsoleTabs.Settings.Ime = $true
    Show-WorkspaceKeyboard
    $script:change = @{Text='ni'; Composing=$true}
    & $callbacks.Editor
    if ($model.GetEditorText() -or $model.Composition -cne 'ni') { throw 'Preedit entered the command' }
    $script:change = @{Text='你😀'; Composing=$false}
    & $callbacks.Editor
    if ($model.GetEditorText() -cne '你😀' -or $model.Composition) { throw 'Commit failed' }
    $script:change = @{Text=''; Delete=$true}
    & $callbacks.Editor
    if ($model.GetEditorText() -cne '你') { throw 'Delete split a scalar' }
    Hide-WorkspaceKeyboard
    $null = & $callbacks.Input @{Type='key'; Action=0; Unicode=-2147483468; KeyCode=75}
    $null = & $callbacks.Input @{Type='key'; Action=0; Unicode=101; KeyCode=33}
    if ($model.GetEditorText() -cne '你é' -or $tab.Session.Runspace) { throw 'Dead-key or worker regression' }
    $model.StartTerminal()
    $tab | Add-Member NoteProperty Pty @{Input=''}
    $tab.Session.Invocation = $true
    try {
        $null = & $callbacks.Input @{Type='key'; Action=0; Unicode=0; KeyCode=20; MetaState=0}
        if ($tab.Pty.Input -cne "`e[B") { throw 'Down arrow did not reach terminal' }
    }
    finally { $tab.Session.Invocation = $null }
    'PASS workspace IME staging, Unicode commit, deletion, dead key, deferred worker and terminal routing'
}
finally {
    foreach ($tab in $global:ConsoleTabs.Items) { $tab.Close() }
}
