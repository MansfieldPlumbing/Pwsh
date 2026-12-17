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

    $dir = [IO.Directory]::CreateTempSubdirectory('psc-compose-')
    $first = Join-Path $dir.FullName 'scalar.ps1'
    $second = Join-Path $dir.FullName 'curve.ps1'
    try {
        [IO.File]::WriteAllText($first, @'
throw 'do not load'
function Interpolate([double]$a, [double]$b, [double]$t) { $a + ($b - $a) * $t }
function Reset-State {}
'@)
        [IO.File]::WriteAllText($second, @'
throw 'do not load'
function Sample-Curve { param([double[]]$points, [double]$t) throw 'do not call' }
function reset-state {}
filter Pass-Through { $_ }
'@)
        $catalog = $api.OpenSemanticIndex($dir.FullName)
        $source = $catalog.Refresh()
        $selection = @($source.Find('^Sample-Curve$')[0], $source.Find('^Interpolate$')[0])
        $newer = $catalog.Refresh()
        [IO.File]::Delete($first)
        [IO.File]::Delete($second)
        $geometry = $runtime.Compose($source, 'Geometry', $selection)
        $sample, $lerp = $geometry.Members
        if ($geometry.GetType() -ne $app.GetType() -or $geometry.Name -cne 'Geometry' -or
            $geometry.Members.Length -ne 2 -or $sample.Name -cne 'Sample-Curve' -or $lerp.Name -cne 'Interpolate' -or
            !$sample.Operation -or !$sample.Static -or !$lerp.Operation -or !$lerp.Static -or
            ($sample.ParameterNames -join ',') -cne 'points,t' -or $sample.ParameterReferences[0].Rank -ne 1 -or
            ($lerp.ParameterNames -join ',') -cne 'a,b,t' -or $lerp.ParameterReferences[2].ClrIdentity -cne [double].AssemblyQualifiedName) {
            throw 'Composed operation order or signatures changed.'
        }
        $scalar = $runtime.Compose($source, 'Animation', @($selection[1]))
        if ($scalar.Members.Length -ne 1 -or $scalar.Members[0].Name -cne 'Interpolate') { throw 'Operation reuse failed.' }
        try { $null = $runtime.Compose($newer, 'Geometry', $selection); throw 'Accepted stale functions.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Unit belongs to a different project snapshot')) { throw } }
        try { $null = $runtime.Compose($source, 'State', $source.Find('(?i)^Reset-State$')); throw 'Accepted a case collision.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Duplicate operation')) { throw } }
        try { $null = $runtime.Compose($source, 'Pipeline', $source.Find('^Pass-Through$')); throw 'Accepted a filter.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Composition requires ordinary top-level functions')) { throw } }
        'PASS cross-file function composition, reuse, typed signatures, snapshot, collision and filter checks'
    }
    finally {
        [IO.File]::Delete($first)
        [IO.File]::Delete($second)
        $dir.Delete()
    }

    $console = $api.OpenSemanticIndex((Resolve-Path "$PSScriptRoot/../scripts/console").ProviderPath).Refresh()
    $operations = $console.Find('^global:(Move-SettingsViewport|Get-SettingsHit|Invoke-SettingsAction)$')
    $settings = $runtime.Compose($console, 'SettingsInteraction', $operations)
    $hit = $settings.Members.Where({ $_.Name -ceq 'global:Get-SettingsHit' })[0]
    if ($settings.Members.Length -ne 3 -or ($hit.ParameterNames -join ',') -ine 'X,Y' -or
        $hit.ParameterReferences[0].ClrIdentity -cne [single].AssemblyQualifiedName) {
        throw 'Lost console settings operations or hit coordinates.'
    }
    'PASS existing console settings operations and hit coordinates'
}
finally { $runtime.Close() }
try { $null = $runtime.Contracts($project, $types); throw 'Accepted a closed runtime.' }
catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Faculty selection session is closed.')) { throw } }
'PASS closed runtime refused acquisition'
