# Exercises the same submission, output and cancellation path as Start-Console.
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../modules/Console.psm1') -Force
Import-Module (Join-Path $PSScriptRoot '../modules/ConsoleSession.psm1') -Force

$model = New-ConsoleModel 80 40
$session = New-ConsoleSession
$profile = Join-Path ([IO.Path]::GetTempPath()) ('pwsh-console-profile-' + [Guid]::NewGuid() + '.ps1')

function Wait-ForSubmission {
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Receive-ConsoleSubmission $session $model)) {
        if ($deadline.Elapsed.TotalSeconds -ge 5) { throw 'Submission did not finish within five seconds.' }
        Start-Sleep -Milliseconds 15
    }
}

function Submit-ConsoleText([string] $Text) {
    $model.EditorInsert($Text)
    Start-ConsoleSubmission $session -Text $model.Submit() -Width $model.GetCols()
    Wait-ForSubmission
}

function Assert-ConsoleOutput([string] $Pattern) {
    $frame = New-ConsoleFrame $model
    [void]$model.Compose($frame)
    $rows = Compare-ConsoleFrame -Previous $null -Next $frame -Columns $model.GetCols() -Rows $model.GetRows()
    $screen = ($rows | Where-Object Kind -eq 'text' | Group-Object Row | ForEach-Object {
        ($_.Group.Text -join '').TrimEnd()
    }) -join "`n"
    if ($screen -notmatch $Pattern) { throw "Expected $Pattern in console output.`n$screen" }
}

try {
    Submit-ConsoleText '$n=41'
    Submit-ConsoleText '$n+1'
    Assert-ConsoleOutput '(?m)^42$'
    Write-Output 'PASS variable persists across submissions'

    Submit-ConsoleText 'function Get-SessionAnswer { $n + 2 }'
    Submit-ConsoleText 'Get-SessionAnswer'
    Assert-ConsoleOutput '(?m)^43$'
    Write-Output 'PASS function persists across submissions'

    [IO.File]::WriteAllText($profile, 'function Get-ProfileAnswer { $n + 3 }')
    Start-ConsoleSubmission $session -ProfilePath $profile -Width $model.GetCols()
    Wait-ForSubmission
    Submit-ConsoleText 'Get-ProfileAnswer'
    Assert-ConsoleOutput '(?m)^44$'
    Write-Output 'PASS profile definitions share the console session'

    Submit-ConsoleText '2,1 | Sort-Object | ForEach-Object { [pscustomobject]@{ Name = "item$_"; Count = $_ } }'
    Assert-ConsoleOutput '(?m)^Name\s+Count\s*\n[-\s]+\nitem1\s+1\s*\nitem2\s+2$'
    Write-Output 'PASS object pipeline formats as a table'

    Submit-ConsoleText 'Write-Error "nonterminating test error"; "after-nonterminating-error"'
    Assert-ConsoleOutput 'nonterminating test error'
    Assert-ConsoleOutput 'after-nonterminating-error'
    Submit-ConsoleText 'throw "terminating test error"'
    Assert-ConsoleOutput 'terminating test error'
    Submit-ConsoleText 'function'
    Assert-ConsoleOutput 'Missing name after function keyword'
    Submit-ConsoleText '"after-terminating-error"'
    Assert-ConsoleOutput 'after-terminating-error'
    Write-Output 'PASS nonterminating, terminating and parse errors with recovery'

    Start-ConsoleSubmission $session -Text '"started"; Start-Sleep -Seconds 30; "uncancelled"' -Width $model.GetCols()
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($deadline.Elapsed.TotalSeconds -ge 5) { throw 'The cancellation test did not start.' }
        Start-Sleep -Milliseconds 15
    } until ($session.Output.Count)
    if (Receive-ConsoleSubmission $session $model) { throw 'Long command completed before cancellation.' }
    Assert-ConsoleOutput '(?m)^started$'
    $model.EditorInsert('$n+4')
    Stop-ConsoleSubmission $session
    Wait-ForSubmission
    Assert-ConsoleOutput 'Command cancelled\.'
    if ($model.GetEditorText() -cne '$n+4') { throw 'Cancellation changed the pending input.' }
    Start-ConsoleSubmission $session -Text $model.Submit() -Width $model.GetCols()
    Wait-ForSubmission
    Assert-ConsoleOutput '(?m)^45$'
    Write-Output 'PASS output and editing while running, cancellation and next submission'

    Submit-ConsoleText 'function Get-UniqueWorkerCompletion { 46 }'
    $model.EditorInsert('Get-UniqueWorkerComp')
    if (-not (Invoke-ConsoleSessionCompletion $session $model) -or
        $model.GetEditorText() -cne 'Get-UniqueWorkerCompletion') { throw 'Tab completion did not see the worker function.' }
    [void]$model.Submit()
    if (Get-Command Get-UniqueWorkerCompletion -ErrorAction SilentlyContinue) { throw 'Worker function leaked into the UI runspace.' }
    Write-Output 'PASS completion uses only the worker session state'

    Start-ConsoleSubmission $session -Text 'Write-Progress -Id 8 Packaging Reading -PercentComplete 42; Start-Sleep 30' -Width 80
    $deadline.Restart()
    do {
        if ($deadline.Elapsed.TotalSeconds -ge 5) { throw 'Progress did not reach the model.' }
        if (Receive-ConsoleSubmission $session $model) { throw 'Progress command finished early.' }
        Start-Sleep -Milliseconds 15
    } until ($session.Progress.Contains(8))
    Assert-ConsoleOutput 'Packaging: Reading \[42%\]'
    Stop-ConsoleSubmission $session
    Wait-ForSubmission
    if ($session.Progress.Count) { throw 'Progress remained active after cancellation.' }
    Submit-ConsoleText 'Write-Progress -Id 9 Cleanup Running; Write-Progress -Id 9 Cleanup -Completed'
    if ($session.Progress.Count) { throw 'Completed progress remained active.' }
    Write-Output 'PASS live progress, completion and cancellation cleanup'

    $worker = $session.Runspace
    Start-ConsoleSubmission $session -Text 'Start-Sleep 30' -Width 80
    Close-ConsoleSession $session
    Close-ConsoleSession $session
    Wait-ForSubmission
    if ($session.Runspace -or $worker.RunspaceStateInfo.State -ne 'Closed') { throw 'The worker runspace was not closed.' }
    Write-Output 'PASS closing a busy session cancels and disposes its worker'
}
finally {
    Close-ConsoleSession $session
    if ($session.Invocation) { Wait-ForSubmission }
    [IO.File]::Delete($profile)
}
