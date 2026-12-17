#requires -Version 7.7
# Use a compiled no-contract runtime built from this exact PSC revision.
param(
    [Parameter(Mandatory)][string] $PscPath,
    [Parameter(Mandatory)][string] $RuntimeDirectory
)
$ErrorActionPreference = 'Stop'
$api = & (Resolve-Path -LiteralPath $PscPath).ProviderPath -Mode Api
$runtime = $api.OpenRuntime((Resolve-Path -LiteralPath $RuntimeDirectory).ProviderPath)
try {
    $index = $api.OpenSemanticIndex((Resolve-Path "$PSScriptRoot/../scripts/graphics").ProviderPath)
    $project = $index.Refresh()
    $types = $project.Units.Where({ $_.Kind -eq 'class' })
    $contracts = $runtime.Contracts($project, $types)
    if ($contracts.GetType().GetElementType().Name -cne 'ScriptTypeContract' -or
        $contracts.Length -ne $types.Count) { throw 'Expected a compiled STS contract per selected type.' }
    for ($i = 0; $i -lt $types.Count; $i++) {
        if ($contracts[$i].Name -cne $types[$i].Name) { throw 'Contract order changed.' }
    }
    $app = $contracts.Where({ $_.Name -ceq 'PixelApp' })[0]
    $twist = $contracts.Where({ $_.Name -ceq 'RubiksTwist' })[0]
    $frame = $app.Members.Where({ $_.Name -ceq 'Frame' })[0]
    $move = $app.Members.Where({ $_.Name -ceq 'Move' })[0]
    if (!$frame.Operation -or $frame.Static -or $frame.ParameterReferences.Length -ne 4 -or
        $frame.ParameterReferences[0].Rank -ne 1 -or $frame.ResultReference.ClrIdentity -cne [bool].AssemblyQualifiedName -or
        ![object]::ReferenceEquals($app, $frame.ReceiverReference.Definition)) { throw 'PixelApp.Frame receiver or signature lost.' }
    if ($null -eq $twist -or ![object]::ReferenceEquals($twist, $move.ResultReference.Definition)) {
        throw 'PixelApp.Move lost the selected RubiksTwist definition.'
    }
    $next = $index.Refresh()
    try { $null = $runtime.Contracts($next, $types); throw 'Accepted stale units.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Unit belongs to a different project snapshot')) { throw } }
    try { $null = $runtime.Contracts($project, $project.Find('^PixelApp.Frame$')); throw 'Accepted a method as a type.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('STS acquisition requires a source type declaration')) { throw } }
    "PASS $($types.Count) graphics contracts, array rank, receiver, sibling identity, stale and non-type rejection"

    # The file is gone before contract acquisition. The top-level throw must never run.
    $dir = [IO.Directory]::CreateTempSubdirectory('psc-sts-')
    $file = Join-Path $dir.FullName 'retained.ps1'
    try {
        [IO.File]::WriteAllText($file, "throw 'never execute'`nenum Shade { Red; Blue }`nclass Paint { [Shade] `$Color }")
        $retained = $api.OpenSemanticIndex($dir.FullName).Refresh()
        $selected = $retained.Units.Where({ $_.Kind -ceq 'class' })
        [IO.File]::Delete($file)
        $pair = $runtime.Contracts($retained, $selected)
        if (!$pair[0].IsEnum -or ![object]::ReferenceEquals($pair[1].Members[0].ResultReference.Definition, $pair[0])) {
            throw 'Retained enum relationship lost.'
        }
        try { $null = $runtime.Contracts($retained, @($selected[0],$selected[0])); throw 'Accepted duplicate declarations.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Duplicate declaration')) { throw } }
        'PASS inert acquisition after source removal, enum identity and duplicate rejection'
    }
    finally {
        [IO.File]::Delete($file)
        $dir.Delete()
    }
}
finally { $runtime.Close() }
try { $null = $runtime.Contracts($project, $types); throw 'Accepted a closed runtime.' }
catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Faculty selection session is closed.')) { throw } }
'PASS closed runtime refused acquisition'
