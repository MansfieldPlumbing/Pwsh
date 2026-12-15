#requires -Version 7.7
# Use the APK builder's compiler and exact script assets. Each suite runs
# in a fresh process so an earlier source import cannot mask a binding error.
param([Parameter(Mandatory)][string] $PscPath)
$ErrorActionPreference = 'Stop'
$PscPath = (Resolve-Path -LiteralPath $PscPath).ProviderPath
$script:RepositoryRoot = Split-Path $PSScriptRoot -Parent
$setup = Join-Path $script:RepositoryRoot 'setup.ps1'
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($setup,[ref]$null,[ref]$errors)
if ($errors) { throw $errors[0] }
foreach ($statement in $ast.EndBlock.Statements) {
    if ($statement -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $statement.Name -in 'New-PscWorkspaceImages','New-PscModuleImage','New-PscDeclarationImage','New-PscAndroidInteropImage','Get-JniFunctionTable','Get-StartupScriptAssets') {
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}
function Import-LibSourceText([string] $Path) {
    [IO.File]::ReadAllText((Join-Path $script:RepositoryRoot "lib/$Path"))
}
$stage = [IO.Directory]::CreateTempSubdirectory('pwsh-workspace-test-')
try {
    $slots = Get-JniFunctionTable
    $interop = New-PscAndroidInteropImage $PscPath $stage.FullName $slots
    $tableType = [Reflection.Assembly]::Load($interop).GetType('PscJniFunctionTable',$true)
    $marshal = [Runtime.InteropServices.Marshal]
    $word = [IntPtr]::Size
    $envPtr = $marshal::AllocHGlobal(($slots.Count+1)*$word)
    try {
        $table = [IntPtr]::Add($envPtr,$word)
        $marshal::WriteIntPtr($envPtr,$table)
        foreach ($entry in $slots.GetEnumerator()) {
            if ($entry.Value -lt 4) { continue }
            $expected = [IntPtr](1000+$entry.Value)
            $marshal::WriteIntPtr($table,$entry.Value*$word,$expected)
            if ($tableType::Address($envPtr,$entry.Key) -ne $expected) { throw "Incorrect slot $($entry.Key)" }
        }
        $marshal::WriteIntPtr($table,$slots.GetVersion*$word,[IntPtr]::Zero)
        try { $null = $tableType::Address($envPtr,'GetVersion'); throw 'Null function admitted' }
        catch { if ($_.Exception.GetBaseException().Message -ne 'JNI slot has no function address.') { throw } }
        'PASS PSC AndroidInterop resolved all 229 JNI slots and refused a missing function'
    }
    finally { $marshal::FreeHGlobal($envPtr) }
    $modules = $stage.CreateSubdirectory('modules')
    $tools = $stage.CreateSubdirectory('tools')
    $image = New-PscWorkspaceImages $PscPath $stage.FullName
    [IO.File]::WriteAllBytes((Join-Path $stage.FullName 'Pwsh.Terminal.dll'),$image.Terminal)
    $path = Join-Path $stage.FullName 'Pwsh.Workspace.dll'
    [IO.File]::WriteAllBytes($path,$image.Workspace)
    $script:StartupScriptAssets = $null
    $NativeExecutable = @('fixture')
    $assets = Get-StartupScriptAssets
    if ($assets.Files.ContainsKey('Workspace.psm1')) { throw 'Duplicate source workspace' }
    foreach ($entry in $assets.Files.GetEnumerator()) {
        [IO.File]::WriteAllBytes((Join-Path $modules.FullName $entry.Key),$entry.Value)
    }
    $runner = Join-Path $stage.FullName 'Run.ps1'
    @'
param($Suite)
$ErrorActionPreference = 'Stop'
$assembly = [Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'Pwsh.Workspace.dll'))
$terminal = [Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'Pwsh.Terminal.dll'))
if ([ConsoleParser].Assembly -ne $terminal) { throw 'Wrong parser assembly' }
$workspace = [ConsoleTabs]::Open($PSScriptRoot)
if ($workspace.GetType().Assembly -ne $assembly -or $workspace.Items.Count -or
    $workspace.Settings.Path -ne (Join-Path $PSScriptRoot 'workspace.prefs')) { throw 'Startup state' }
& (Join-Path $PSScriptRoot "tools/$Suite")
'@ | Set-Content -LiteralPath $runner
    foreach ($suite in 'Test-ConsoleTabs.ps1','Test-ConsolePty.ps1','Test-ConsoleTerminal.ps1') {
        Copy-Item (Join-Path $PSScriptRoot $suite) $tools.FullName
        & (Get-Process -Id $PID).Path -NoProfile -File $runner $suite
        if ($LASTEXITCODE) { throw "Compiled workspace failed $suite" }
    }
    "PASS PSC workspace $($image.Workspace.Length) bytes, terminal $($image.Terminal.Length) bytes, CoreLib only"
}
finally { $stage.Delete($true) }
