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
function Save-CanvasState { 1 }
function Restore-CanvasState {}
function Set-CanvasClip { $true }
function Start-LooperTimer {}
function Add-CanvasRect {}
function Measure-CanvasText($text,$Size) { return $text.Length*$Size*0.56 }
function Send-PwshPty($Pty,$Text) { $Pty.Log += $Text }
foreach ($statement in $ast.EndBlock.Statements) {
    if (($statement -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $statement.Name -in 'global:Switch-ConsoleTab','global:Update-TabFocus','global:Show-WorkspaceSettings',
        'global:Invoke-SettingsAction','global:Get-SettingsHit','global:Move-SettingsViewport','global:Open-AppMenu','global:Show-AppMenu','global:Invoke-AppMenuInput') -or $statement.Extent.Text.StartsWith('Register-InputHandler ')) {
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
$global:ConsoleLayout=@{Left=0;Top=100;Width=700;Height=850;Unit=100}
$global:WorkspaceTools=@('codex','pwsh-stdio','test','more','extra')
Import-Module "$PSScriptRoot/../modules/WorkspaceProfiles.psm1"
$profileDir=[IO.Directory]::CreateTempSubdirectory('profile-input-')
$global:Profiles=Get-WorkspaceProfiles $profileDir.FullName 'legacy' $global:WorkspaceTools
Key 44 0x1001
Show-AppMenu 1
if (!$global:AppMenu.Paged) { throw 'Missing pagination' }
Touch 0 500 150
Touch 1 500 150
Show-AppMenu 1
if ($global:AppMenu.Section -ne 1) { throw 'Open tabs header missed' }
Touch 0 180 250
Touch 3 180 250
Touch 1 180 250
if ($tabs.Active -ne $b) { throw 'Cancelled selection' }
Key 20 0
Show-AppMenu 1
Key 66 0
if ($tabs.Active -ne $a -or $global:AppMenu) { throw 'Open tabs selection failed' }
$tabs.Select($b)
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
    foreach ($region in $global:SettingsLayout) {
        if ($region.X -lt 0 -or $region.R -gt $width -or $region.B -gt 900) { throw 'Settings bounds' }
        if ((Get-SettingsHit (($region.X+$region.R)/2) (($region.Y+$region.B)/2)) -ne $region.Command) { throw 'Unreachable card' }
    }
    Key 61 0
    if ($tabs.Settings.FocusCommand -ne 5) { throw 'Keyboard card focus' }
    $hit=$global:SettingsLayout.Where({$_.Command -eq 101})[0]
    Touch 0 ($hit.X+10) ($hit.Y+10)
    Touch 1 ($hit.X+10) ($hit.Y+10)
    if ($tabs.Settings.Category -ne 1) { throw 'Category activation' }
    Show-WorkspaceSettings 1 0 100 $width 800 100
    $toggle=$global:SettingsLayout.Where({$_.Command -eq 3})[0]
    Touch 0 ($toggle.X+10) ($toggle.Y+10)
    Touch 3 ($toggle.X+10) ($toggle.Y+10)
    if (!$tabs.Settings.Haptics) { throw 'Cancelled settings tap applied' }
    Key 22 0
    Show-WorkspaceSettings 1 0 100 $width 800 100
    if ($tabs.Settings.Category -ne 2 -or 12 -notin $global:SettingsLayout.Command) { throw 'Missing tab controls' }
    Key 22 0
    Show-WorkspaceSettings 1 0 100 $width 800 100
    Invoke-SettingsAction 32
    Show-WorkspaceSettings 1 0 100 $width 800 100
    if ($global:SettingsViewport.Choices.Count -ne 17) { throw 'Palette options' }
    Invoke-SettingsAction 201
    if ((Get-ProfileChoice $global:Profiles PowerShell Schemes) -ne 'Dimidium') { throw 'Default scheme' }
    Key 22 0
}
$profileDir.Delete($true)
Show-WorkspaceSettings 1 0 100 700 800 100
$viewport=$global:SettingsViewport
if ($viewport.Limit -le 0) { throw 'Settings shrank to fit' }
$zoom=$tabs.Settings.Zoom
Touch 0 640 510
Touch 2 640 290
Touch 1 640 290
if ($viewport.Offset -le 0 -or $tabs.Settings.Zoom -ne $zoom) { throw 'Drag activated a setting' }
Show-WorkspaceSettings 1 0 100 700 800 100
if ((Get-SettingsHit 50 145) -ne 10) { throw 'Scrolled content covered navigation' }
Move-SettingsViewport 10000
Show-WorkspaceSettings 1 0 100 700 800 100
if ($viewport.Offset -ne $viewport.Limit -or 33 -notin $global:SettingsLayout.Command) { throw 'Unreachable last card' }
foreach ($hit in $global:SettingsLayout) {
    if ($hit.Command -lt 100 -and $hit.Command -ne 10 -and ($hit.Y -lt $viewport.Top -or $hit.B -gt $viewport.End)) { throw 'Unclipped hit region' }
}
# Wheel up from the bottom and clamp at the beginning.
$null=& $inputHandler @{Type='motion';Action=8;X=600;Y=600;Pointers=1;VScroll=100}
if ($viewport.Offset -ne 0) { throw 'Wheel scroll' }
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
# Exercise the actual strict-mode presenter including its first (empty) buffer.
& {
    Set-StrictMode -Version 3
    $file=(Resolve-Path "$PSScriptRoot/../modules/AndroidCanvas.psm1").ProviderPath
    $tree=[Management.Automation.Language.Parser]::ParseFile($file,[ref]$null,[ref]$null)
    foreach ($node in $tree.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in 'Add-CanvasPixels','Remove-CanvasPixels') {
            . ([scriptblock]::Create($node.Extent.Text))
        }
    }
    $script:JniEnv=[IntPtr]1
    $calls=[Collections.Generic.List[string]]::new()
    $script:Jni=@{
        CallVoidMethodA=1;CallStaticObjectMethodA=2
        GetStaticObjectField=[Func[IntPtr,IntPtr,IntPtr,IntPtr]]{[IntPtr]2}
        NewGlobalRef=[Func[IntPtr,IntPtr,IntPtr]]{param($e,$v) $calls.Add('retain');$v}
        DeleteGlobalRef=[Action[IntPtr,IntPtr]]{param($e,$v) if ($v -ne 1) { $calls.Add('release') }}
    }
    function Get-JavaClass { [IntPtr]1 }
    function Get-JavaField { [IntPtr]2 }
    function Get-JavaMethod($type,$name) { $name }
    function Assert-NoJavaException {}
    function Remove-JavaLocalRef {}
    function Get-JniFunction($name) {
        if ($name -eq 'NewIntArray') { return [Func[IntPtr,int,IntPtr]]{[IntPtr]3} }
        return [Action[IntPtr,IntPtr,int,int,IntPtr]]{
            param($e,$a,$at,$n,$ptr)
            if ($n -ne 4 -or [Runtime.InteropServices.Marshal]::ReadInt32($ptr,12) -ne 42) { throw 'Invalid transfer' }
            $calls.Add('copy')
        }
    }
    function Invoke-JavaCall($fn,$receiver,$method,$arguments) {
        $calls.Add($method)
        if ($method -eq 'createBitmap') { return [IntPtr]4 }
    }
    $buffer=@{}
    Add-CanvasPixels 1 $buffer @(0,0,0,42) 2 1
    Add-CanvasPixels 1 $buffer @(0,0,0,42) 2 2
    Remove-CanvasPixels $buffer
    Remove-CanvasPixels $buffer
    if (($calls -join ' ') -ne 'createBitmap setDensity retain retain copy setPixels scale drawBitmap copy setPixels scale drawBitmap release release') {
        throw "Unexpected JNI calls $calls"
    }
    'PASS strict Canvas first frame, bitmap reuse and idempotent release'
}

# The compiled suite stages the same PixelApp.dll as the Android builder.
$pixelPath = Join-Path $PSScriptRoot '../Pwsh.PixelApp.dll'
if (Test-Path $pixelPath) {
    $type=[Reflection.Assembly]::LoadFrom((Resolve-Path $pixelPath).ProviderPath).GetType('PixelApp',$true)
    $app=[Activator]::CreateInstance($type)
    $session=[Activator]::CreateInstance($tabs.GetType().Assembly.GetType('PixelSession',$true))
    foreach ($name in 'Frame','Input','Pointer','Key','Labels') {
        $field=$session.GetType().GetField($name)
        $field.SetValue($session,$type.GetMethod($name).CreateDelegate($field.FieldType,$app))
    }
    function global:Move-CanvasOrigin($canvas,$x,$y) {
        if ($x -ne 0 -or $y -ne 250) { throw 'Incorrect letterboxing' }
    }
    function global:Add-CanvasPixels($canvas,$buffer,$pixels,$side,$scale) {
        if ($side -ne 512 -or $scale -ne 2 -or $pixels.Length -ne 262144) { throw 'Incorrect pixel mapping' }
        $buffer.Drawn=$true
    }
    function global:Remove-CanvasPixels($buffer) { $buffer.Released=$true }
    $tabs.Pixel=$session
    Open-PixelTab $tabs
    $view=$tabs.Active
    $state=$view.App.State
    & $view.App.Draw $state 1 1024 1524
    if (!$state.Buffer.Drawn -or $view.Caption -ne 'Cube') { throw 'Missing frame' }
    foreach ($phase in 0,2) {
        $null=& $view.App.Input $state @{Action=$phase;Pointers=1} (520+100*$phase) 770
    }
    if (!$app.Held) { throw 'Tab failed to capture slice' }
    Switch-ConsoleTab -1
    if ($app.Held -or $state.Down) { throw 'Pointer survived deactivation' }
    Open-PixelTab $tabs
    if ($tabs.Active -ne $view -or $tabs.Items.Count -ne 3) { throw 'Reopen duplicated tab' }
    if (!$tabs.Close() -or !$state.Buffer.Released -or $session.Pixels) { throw 'Leaked tab resources' }
    Open-PixelTab $tabs
    if ($tabs.Active -eq $view -or $tabs.Active.App.Pixel -ne $session) { throw 'Reopen lost session' }
    'PASS compiled app tab, input projection, focus cancellation, resource release and reopen'
}
