#requires -Version 7.7
param([Parameter(Mandatory)][string]$PscPath)
$ErrorActionPreference = 'Stop'
$api = & (Resolve-Path -LiteralPath $PscPath).ProviderPath -Mode Api
$dir = [IO.Directory]::CreateTempSubdirectory('psc lint ')
$source = Join-Path $dir.FullName 'sample.ps1'
$broken = Join-Path $dir.FullName 'broken.ps1'
try {
    # Inert source. Neither the dynamic command nor the broken script may run.
    [IO.File]::WriteAllText($source, @'
function Get-Helper { 42 }
function Invoke-Sample {
    param([string] $code)
    $value = Get-Helper
    Invoke-Expression $code
    return $value
}
'@)
    [IO.File]::WriteAllText($broken, 'function Broken { 1 + }')
    $project = $api.EnterProject($dir.FullName)
    $audit = $api.OpenSemanticIndex($dir.FullName).Refresh()
    if ($project.LintStatus() -ne 'Unexamined' -or $project.Lint.Count -or
        $project.Units.Count -ne 5 -or $project.Edges.Count -ne 2 -or
        $project.Edges.Where({ $_.Resolution -eq 'Bound' }).Count -ne 1 -or
        'ParseFailure' -notin $project.Diagnostics.Rule -or
        $audit.LintStatus() -ne 'Findings' -or $audit.Lint.Count -ne 1) {
        throw 'Graph coverage, parse errors or eager audit changed.'
    }
    $null = $api.SessionStep('Invoke-Sample\Get-Helper')
    if ('Lint' -notin $api.SessionComplete('Lin') -or $project.LintStatus() -ne 'Unexamined') {
        throw 'Navigation or completion triggered lint.'
    }
    $prompt = $api.SessionPrompt()
    $rows = $api.SessionStep('Lint')
    $actual = $api.LintProject()
    if ($api.SessionPrompt() -cne $prompt -or !($rows -like 'DynamicCodeExecution sample.ps1:5*') -or
        $actual.Length -ne 1 -or $project.LintStatus() -ne 'Findings' -or
        ![object]::ReferenceEquals($actual[0], $project.Lint[0])) { throw 'Lost selection or finding identity.' }
    foreach ($property in 'File','Rule','Line','Detail','Identity','Scope') {
        if ($actual[0].$property -cne $audit.Lint[0].$property) { throw "Changed finding $property" }
    }
    if ($actual[0].Extent.Text -cne $audit.Lint[0].Extent.Text) { throw 'Changed extent.' }
    $single = $api.EnterProject($source)
    if ($single.Changes().Length) { throw 'Sibling included in single-file snapshot.' }
    [IO.File]::WriteAllText($source, 'function Get-Helper { 42 }')
    try { $null = $api.LintProject(); throw 'Lint accepted a changed file.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Project changed.')) { throw } }
    if ($single.LintStatus() -ne 'Failed' -or $single.Lint.Count) { throw 'Stale lint disposition lost.' }
    $current = $api.RefreshProject()
    if ($current.LintStatus() -ne 'Unexamined') { throw 'Refresh inherited old findings.' }
    $null = $api.LintProject()
    if ($current.LintStatus() -ne 'Clean' -or $current.Lint.Count -or
        $project.LintStatus() -ne 'Findings') { throw 'Clean and retained revisions confused.' }
    'PASS deferred/eager lint, coverage, finding identity, completion, stale refusal and clean refresh'
}
finally {
    $api.CloseSession()
    [IO.File]::Delete($source)
    [IO.File]::Delete($broken)
    $dir.Delete()
}
