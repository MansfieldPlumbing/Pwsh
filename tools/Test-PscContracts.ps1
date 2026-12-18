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
        [IO.File]::WriteAllText($file, @'
throw 'never execute'
enum Shade { Red; Blue }
class Paint {
    [Shade] $Color
    [int] $X
    [long] $Y
    [int32] $Z
    [uint32] $Unsigned
}
'@)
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

        # Use the same loaded STS and HandleTable faculties as the acquired definition.
        $contractType = $pair[1].GetType()
        $fields = $pair[1].Members[1..3]
        $reference = $fields[0].ResultReference.GetType()
        $i32 = $reference::Signed(32)
        $i64 = $reference::Signed(64)
        if ($i32.ClrIdentity -or $i64.ClrIdentity -or $reference::Same($i32,$i64) -or
            !$reference::Same($i32,$fields[0].ResultReference) -or
            !$reference::Same($i64,$fields[1].ResultReference) -or
            !$reference::Same($i32,$fields[2].ResultReference) -or
            $reference::ManagedScalar($i32) -ne [int] -or $reference::ManagedScalar($i64) -ne [long]) {
            throw 'Signed scalar or adapter identity mismatch.'
        }
        $impostor = $reference::new()
        $impostor.Spelling = 'I32'
        foreach ($bad in @($impostor,$pair[1].Members[4].ResultReference,$pair[1].Members[0].ResultReference)) {
            try { $null = $contractType::ScalarStorageWidth($bad); throw 'Accepted non-scalar.' }
            catch { if ($_.Exception.GetBaseException() -isnot [NotSupportedException]) { throw } }
        }
        $record = $contractType::new()
        $record.Members = $fields
        foreach ($field in $fields) { $field.ResultReference.ClrIdentity = $null }
        if ($contractType::SealStorageLayout($record) -ne 6 -or
            (($fields | ForEach-Object { $contractType::StorageFieldSlot($record,$_) }) -join ',') -ne '0,2,4') {
            throw 'Mixed signed storage layout changed.'
        }
        $reflection = $contractType.Assembly.GetType('ScriptTypeReflection',$true)
        $handles = $reflection.GetMethod('AllocateInstance').GetParameters()[0].ParameterType
        $space = $handles::Create(4)
        $descriptor = $handles::Register($space,0,$record,$contractType,$null)
        try {
            $instance = $reflection::AllocateInstance($space,0,$descriptor)
            $lease = $handles::OpenStorage($space,$instance,$descriptor)
            try {
                if ($reflection::ReadFieldScalar($space,$lease,$descriptor,$record,$fields[1],$i64) -ne 0) { throw 'Expected zero initialization.' }
                foreach ($value in [int]::MinValue,[int]::MaxValue) {
                    $reflection::WriteFieldScalar($space,$lease,$descriptor,$record,$fields[0],$i32,$value)
                    if ($reflection::ReadFieldScalar($space,$lease,$descriptor,$record,$fields[0],$i32) -ne $value) { throw 'I32 mismatch.' }
                }
                foreach ($value in [long]::MinValue,[long]::MaxValue) {
                    $reflection::WriteFieldScalar($space,$lease,$descriptor,$record,$fields[1],$i64,$value)
                    if ($reflection::ReadFieldScalar($space,$lease,$descriptor,$record,$fields[1],$i64) -ne $value) { throw 'I64 mismatch.' }
                }
                try { $reflection::WriteFieldScalar($space,$lease,$descriptor,$record,$fields[0],$i32,2147483648L); throw 'Accepted I32 overflow.' }
                catch { if ($_.Exception.GetBaseException() -isnot [OverflowException]) { throw } }
                if ($reflection::ReadFieldScalar($space,$lease,$descriptor,$record,$fields[0],$i32) -ne [int]::MaxValue) { throw 'Overflow changed storage.' }
                $twin = $contractType::new()
                $twin.Members = $fields
                $null = $contractType::SealStorageLayout($twin)
                try { $null = $reflection::ReadFieldScalar($space,$lease,$descriptor,$twin,$fields[0],$i32); throw 'Accepted different definition.' }
                catch { if ($_.Exception.GetBaseException() -isnot [InvalidCastException]) { throw } }
                $null = $handles::Revoke($space,$instance)
                try { $null = $handles::OpenStorage($space,$instance,$descriptor); throw 'Reopened withdrawn storage.' }
                catch { if (!$_.Exception.GetBaseException().Message.Contains('revoked or stale')) { throw } }
            } finally {
                $handles::Close($space,$lease)
                $null = $handles::Revoke($space,$instance)
            }
            if ($handles::State($space,$instance) -ne 'Stale') { throw 'Retired storage still live.' }
        } finally { $null = $handles::Revoke($space,$descriptor) }
        'PASS STS I32/I64 identity, alignment, limits, overflow, definition checks and withdrawal without CLR names'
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
        $memberType = $lerp.GetType()
        $other = $scalar.Members[0]
        $fresh = $runtime.Compose($newer, 'Geometry', $newer.Find('^Interpolate$')).Members[0]
        if (![object]::ReferenceEquals($source.SourceOf($sample), $selection[0]) -or
            ![object]::ReferenceEquals($source.SourceOf($lerp), $selection[1]) -or
            ![object]::ReferenceEquals($source.SourceOf($other), $selection[1]) -or
            !$memberType::SameSource($lerp,$other) -or !$memberType::SameSource($lerp,$fresh) -or
            $memberType::SameSource($lerp,$sample) -or $memberType::SameSource($frame,$frame) -or
            $lerp.SourceFile -cne 'scalar.ps1' -or $lerp.SourceLine -ne 2 -or $lerp.SourceOffset -le 0 -or
            [Convert]::ToHexString($lerp.SourceSha256) -ine $source.Sources.Where({$_.File -eq 'scalar.ps1'})[0].Sha256) {
            throw 'Source coordinates or live STS relationship lost after removing the files.'
        }
        try { $null = $newer.SourceOf($lerp); throw 'Accepted a member from a different snapshot.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Unit belongs to a different project snapshot')) { throw } }
        $twins = $source.Find('(?i)^Reset-State$')
        $left = $runtime.Compose($source,'Left',@($twins[0])).Members[0]
        $right = $runtime.Compose($source,'Right',@($twins[1])).Members[0]
        if ($memberType::SameSource($left,$right) -or ![object]::ReferenceEquals($source.SourceOf($right),$twins[1])) {
            throw 'Conflated same-name functions across files.'
        }
        'PASS STS source coordinates, exact reverse lookup, same-name separation and stale rejection'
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

# The console and API share snapshots. Opening one file must leave its neighbors alone.
$dir = [IO.Directory]::CreateTempSubdirectory('psc session ')
$one = Join-Path $dir.FullName 'First.ps1'
$two = Join-Path $dir.FullName 'Second.ps1'
$before = (Get-Location).Path
try {
    [IO.File]::WriteAllText($one, "throw 'never execute'`nfunction Blend([double] `$x){ `$x }")
    [IO.File]::WriteAllText($two, "throw 'never execute'`nclass Surface { [int] `$Width }")
    $null = $api.SessionStep('Runtime "' + $RuntimeDirectory + '"')
    $null = $api.SessionStep('Project "' + $one + '"')
    $original = $api.Project()
    if ($api.SessionPrompt() -cne 'First> ' -or $original.Files.Count -ne 1 -or
        $api.ProjectUnits('Surface').Length -or 'Read Blend' -notin $api.SessionComplete('Read Bl')) {
        throw 'Single file selection or completion failed.'
    }
    $null = $api.SessionStep('Blend')
    if ($api.SessionPrompt() -cne 'First\Blend> ' -or $api.SessionStep('Read')[0] -notlike 'function Blend*') {
        throw 'Unit focus or retained read failed.'
    }
    $null = $api.SessionStep('..')
    if ('Mix' -notin $api.SessionStep('Compose Mix Blend')) { throw 'Session composition failed.' }
    $blend = $api.SelectUnit('Blend')
    $mix = $api.InspectContract('Mix', @($blend))
    if ($mix.Members[0].ParameterReferences[0].ClrIdentity -cne [double].AssemblyQualifiedName) {
        throw 'Typed session contract lost the scalar input type.'
    }
    $null = $api.SessionStep('"' + $two + '"')
    if ('Surface' -notin $api.SessionStep('Contract Surface')) { throw 'Session type inspection failed.' }
    [IO.File]::WriteAllText($one, 'function Updated {}')
    if (![object]::ReferenceEquals($original, $api.EnterProject($one)) -or !$api.ProjectUnits('Blend').Length) {
        throw 'Returning to the project reacquired it.'
    }
    try { $null = $api.EnterProject("$one.missing"); throw 'Missing project accepted.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Semantic index requires')) { throw } }
    if (![object]::ReferenceEquals($original, $api.Project())) { throw 'Failed switch lost the current project.' }
    $null = $api.SessionStep('Refresh')
    if ($api.Project().SourceRevision -ne 2 -or !$api.ProjectUnits('Updated').Length -or
        !$original.Find('^Blend$').Length) { throw 'Refresh violated snapshot isolation.' }
    try { $null = $api.InspectContract('Mix', @($blend)); throw 'Accepted stale session selection.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Unit belongs to a different project snapshot')) { throw } }
    [IO.File]::WriteAllText($two, 'function Unfinished {')
    $null = $api.EnterProject($two)
    $null = $api.SessionStep('Refresh')
    if (!($api.SessionStep('Diagnostics') -like 'ParseFailure *')) { throw 'Missing source diagnostic.' }
    $null = $api.SessionStep('..')
    if ($api.SessionPrompt() -cne 'PSC> ' -or !($api.SessionStep('Modes') -like 'Compile *')) {
        throw 'Root navigation or compiler mode discovery failed.'
    }
    $last = $api.EnterProject($one)
    $null = $api.SessionStep('Exit')
    if ((Get-Location).Path -cne $before -or [object]::ReferenceEquals($last, $api.EnterProject($one))) {
        throw 'Host location or session cleanup failed.'
    }
    'PASS project prompts, single-file acquisition, navigation, completion, STS, switching, refresh and exit'
}
finally {
    $api.CloseSession()
    [IO.File]::Delete($one)
    [IO.File]::Delete($two)
    $dir.Delete()
}
