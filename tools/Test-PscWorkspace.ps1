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
        $statement.Name -in 'New-PscPixelImage','New-PscGeometryLibrary','New-PscWorkspaceImages','New-PscModuleImage','New-PscDeclarationImage','New-PscAndroidInteropImage','Get-JniFunctionTable','Get-StartupScriptAssets') {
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
    $SettingsFirst = $true
    $image = New-PscWorkspaceImages $PscPath $stage.FullName
    [IO.File]::WriteAllBytes((Join-Path $stage.FullName 'Pwsh.Terminal.dll'),$image.Terminal)
    $path = Join-Path $stage.FullName 'Pwsh.Workspace.dll'
    [IO.File]::WriteAllBytes($path,$image.Workspace)
    & (Get-Process -Id $PID).Path -NoProfile -File "$PSScriptRoot/Test-PscSettings.ps1" -AssemblyPath $path
    if ($LASTEXITCODE) { throw 'Settings startup test failed' }
    $app = New-PscPixelImage $PscPath $stage.FullName (Join-Path $script:RepositoryRoot 'scripts/graphics/Cube.ps1')
    $appPath = Join-Path $stage.FullName 'Pwsh.PixelApp.dll'
    [IO.File]::WriteAllBytes($appPath,$app.Bytes)
    & (Get-Process -Id $PID).Path -NoProfile -File "$PSScriptRoot/Test-PscPixels.ps1" -WorkspacePath $path -AppPath $appPath
    if ($LASTEXITCODE) { throw 'Compiled pixel application failed' }
    $geometry = New-PscGeometryLibrary $PscPath $stage.FullName $image.Workspace
    $repeat = New-PscGeometryLibrary $PscPath $stage.FullName $image.Workspace
    if (![Linq.Enumerable]::SequenceEqual[byte]($geometry,$repeat)) { throw 'Non-deterministic ARM64 library' }
    # Mutate acquired IR, leaving the workspace and compiler untouched.
    $api = & $PscPath -Mode Api
    $leaf = & $PscPath -Mode AnalyzeCilIr -MetadataOnly -AssemblyPath $path -ClassName ConsoleTabs -MethodNames PinchSize
    function Assert-RejectedLeaf([string] $Reason) {
        try { [void]$api.LowerA64Float64($leaf) }
        catch {
            if (!$_.Exception.GetBaseException().Message.Contains($Reason)) { throw }
            return
        }
        throw "PSC admitted invalid IR ($Reason)"
    }
    [void]$api.LowerA64Float64($leaf)
    $block = $leaf.Blocks[0]
    $op = $block.Instructions | Where-Object Operation -eq div
    $leaf.Source.ParameterTypes[0] = [int]
    Assert-RejectedLeaf 'Only double'
    $leaf.Source.ParameterTypes[0] = [double]
    $block.Edges[0].Target++
    Assert-RejectedLeaf 'unconditional jump'
    $block.Edges[0].Target--
    $op.Operation = 'rem'
    Assert-RejectedLeaf 'Unsupported A64 operation'
    $op.Operation = 'div'
    $first = $op.Inputs[0]
    $op.Inputs[0] = $op.Result
    Assert-RejectedLeaf 'Use before definition'
    $op.Inputs[0] = $first
    $extra = foreach ($i in 1..14) {
        $node = [Activator]::CreateInstance($op.GetType())
        $node.Operation = 'mul'
        $node.Opcode = [Reflection.Emit.OpCodes]::Mul
        $node.Inputs = $op.Inputs
        $node.Result = $leaf.Types.Count
        $leaf.Types.Add([double])
        $node
    }
    $block.Instructions = $block.Instructions[0..($block.Instructions.Length-2)] + $extra + $block.Instructions[-1]
    Assert-RejectedLeaf 'register-resident'
    'PASS AArch64 rejected wrong type, edge, operation, use before definition and register overflow'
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
    foreach ($suite in 'Test-ConsoleTabs.ps1','Test-ConsoleInput.ps1','Test-WorkspaceProfiles.ps1','Test-ConsolePty.ps1','Test-ConsoleTerminal.ps1') {
        Copy-Item (Join-Path $PSScriptRoot $suite) $tools.FullName
        & (Get-Process -Id $PID).Path -NoProfile -File $runner $suite
        if ($LASTEXITCODE) { throw "Compiled workspace failed $suite" }
    }
    "PASS PSC workspace $($image.Workspace.Length) bytes, terminal $($image.Terminal.Length) bytes, CoreLib only"
}
finally { $stage.Delete($true) }
