#requires -Version 7.7
# Exercise all backends without the Android runtime pack or a signing key.
$ErrorActionPreference='Stop'
$script:RepositoryRoot=Split-Path $PSScriptRoot -Parent
$script:LibDirectory=Join-Path $script:RepositoryRoot lib
$script:PackageName='dev.mansfieldplumbing.pwsh.codextest'
$script:ManagedNamespace='Dev.MansfieldPlumbing.Pwsh'
$script:BuildContext=@{}
$tree=[Management.Automation.Language.Parser]::ParseFile((Join-Path $script:RepositoryRoot setup.ps1),[ref]$null,[ref]$null)
foreach ($node in $tree.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst] -or
        ($node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -in '$script:Targets','$script:LibRootManifestPath','$script:LibRootManifestSha256')) {
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
foreach ($Architecture in 'arm64','arm32','x64') {
    $script:Target=$script:Targets[$Architecture]
    $entry=@{Name='test.dll';Offset=64;Size=32}
    $lib=(New-NativeHostLibrary @($entry) 'libstore.so' 'store').Library
    $image=Read-ElfImage -Image $lib.Bytes
    $elf=Get-ElfConstants
    if (!($image.Tags[[uint64]$elf.DT_FLAGS_1] -band $elf.DF_1_NODELETE)) { throw 'Host can be unloaded' }
    $steps=$lib.Functions['ANativeActivity_onCreate']
    $check=@($steps.Where({$_.Data -eq 'runPowerShell' -and $_.Op -like 'load*'}))
    $branch=@($steps.Where({$_.Label -eq 'attach'}))
    $init=@($steps.Where({$_.Import -eq 'coreclr_initialize'}))
    $attach=@($steps.Where({$_.Name -eq 'attach'}))
    $call=@($steps.Where({$_.Op -eq 'call-data' -and $_.Data -eq 'runPowerShell'}))
    $order=@($check)+$branch+$init+$attach+$call
    $last=-1
    foreach ($op in $order) {
        $index=[array]::IndexOf($steps,$op)
        if ($index -le $last) { throw 'Incorrect activity entry order' }
        $last=$index
    }
    if ($order.Count -ne 5 -or $branch[0].Op -notin 'cbnz','bne','jnz') { throw 'Missing warm attachment path' }
    "PASS $Architecture native host has a verified warm attachment branch and process lifetime"
}
