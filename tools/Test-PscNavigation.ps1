#requires -Version 7.7
param([Parameter(Mandatory)][string]$PscPath)
$ErrorActionPreference = 'Stop'
$api = & (Resolve-Path -LiteralPath $PscPath).ProviderPath -Mode Api
$dir = [IO.Directory]::CreateTempSubdirectory('psc-route-')
$file = Join-Path $dir.FullName 'Curves.ps1'
try {
    [IO.File]::WriteAllText($file, @'
throw 'Never execute during navigation'
function Bezier { param([double]$t) $t }
function Evaluate { Bezier 0.2; Bezier 0.4; Missing-Operation }
function Animate { Bezier 0.8 }
function Render { Evaluate }
function Other {}
'@)
    $project = $api.EnterProject($file)
    $null = $api.SessionStep('Bezier')
    $direct = $api.Breadcrumbs()[0]
    if ($api.SessionPrompt() -cne 'Curves\Bezier> ' -or ![object]::ReferenceEquals($direct,$api.SelectUnit('Bezier'))) {
        throw 'Direct selection lost identity.'
    }
    $null = $api.SessionStep('Render\Evaluate\Bezier')
    $trail = $api.Breadcrumbs()
    if ($trail.Count -ne 3 -or ![object]::ReferenceEquals($direct,$trail[-1]) -or
        $api.SessionPrompt() -cne 'Curves\Render\Evaluate\Bezier> ') { throw 'Route did not converge.' }
    $trail[0] = $direct
    if ($api.Breadcrumbs()[0].Name -ne 'Render') { throw 'Caller could mutate session history.' }
    $null = $api.SessionStep('..')
    $evaluate = $api.Breadcrumbs()[-1]
    $sites = $evaluate.Callees()
    $edge = $sites.Where({ $null -ne $_.Callee() })[0]
    $unknown = $sites.Where({ $null -eq $_.Callee() })[0]
    $rows = $api.SessionStep('Callees')
    if ($api.SessionPrompt() -cne 'Curves\Render\Evaluate> ' -or
        $sites.Length -ne 3 -or $rows.Length -ne 2 -or !($rows -like 'Unresolved *Missing-Operation*') -or
        'Callees Bezier' -notin $api.SessionComplete('Callees Be') -or
        'Render\Evaluate\Bezier' -notin $api.SessionComplete('Render\Evaluate\B') -or
        'Callees Other' -in $api.SessionComplete('Callees ')) { throw 'Endpoint list, completion or backtracking failed.' }
    foreach ($bad in 'Callees Other','Render\Evaluate\Other','Callees Missing-Operation') {
        try { $null = $api.SessionStep($bad); throw "Accepted $bad" }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('No bound endpoint')) { throw } }
    }
    foreach ($incoming in $true,$false) {
        try { $null = $api.Follow($unknown,$incoming); throw 'Accepted unresolved site.' }
        catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Expected a bound call site')) { throw } }
    }
    if ($api.SessionPrompt() -cne 'Curves\Render\Evaluate> ') { throw 'Failed hop moved the focus.' }
    if (![object]::ReferenceEquals($direct,$api.Follow($edge,$false))) { throw 'Typed follow lost identity.' }
    if (![object]::ReferenceEquals($evaluate,$api.Follow($edge,$true))) { throw 'Reverse typed follow failed.' }
    $null = $api.SessionStep('Callees Bezier')
    $null = $api.SessionStep('Callers Animate')
    $null = $api.SessionStep('..')
    if (![object]::ReferenceEquals($direct,$api.Breadcrumbs()[-1]) -or $api.SessionStep('Read')[0] -notlike 'function Bezier*') {
        throw 'Reverse traversal lost the selected declaration.'
    }
    $null = $api.SessionStep('Animate\Bezier')
    if (![object]::ReferenceEquals($direct,$api.Breadcrumbs()[-1])) { throw 'Second route did not converge.' }
    $null = $api.SessionStep('Refresh')
    if ($api.Breadcrumbs().Count) { throw 'Refresh retained old route.' }
    $api.Visit($api.SelectUnit('Evaluate'))
    try { $null = $api.Follow($edge,$false); throw 'Accepted stale call site.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Expected a bound call site')) { throw } }
    try { $api.Visit($direct); throw 'Accepted stale unit.' }
    catch { if (!$_.Exception.GetBaseException().Message.StartsWith('Unit belongs to a different project snapshot')) { throw } }
    $api.CloseSession()
    if ($api.Breadcrumbs().Count) { throw 'Close retained route.' }
    'PASS direct and convergent paths, reverse calls, repeated sites, completion, rollback and snapshot isolation'
}
finally {
    $api.CloseSession()
    [IO.File]::Delete($file)
    $dir.Delete()
}
