# Install as a private app in the separate Codex test package only.
# Open the app explicitly. Approval happens on the user's other device.
param([switch]$Diagnostics)
$ErrorActionPreference = 'Stop'
$null = Invoke-PwshNative codex -ArgumentList @('login','status') -Stderr Information -InformationAction SilentlyContinue
if ($LASTEXITCODE -ne 0) {
    Invoke-PwshNative codex -ArgumentList @('login','--device-auth') -Stderr Information -InformationAction Continue 6>&1 |
        ForEach-Object { [string]$_ }
    if ($LASTEXITCODE -ne 0) { throw "Device login failed ($LASTEXITCODE)." }
}
'Signed in. Checking Codex exec...'
$messages = @(Invoke-PwshNative codex -ArgumentList @(
    'exec','--skip-git-repo-check','--ephemeral','--sandbox','read-only','-'
) -InputText 'Reply with only the result of 127 times 19. Do not use tools.' -Stderr Information -InformationAction Continue 6>&1)
$exitCode = $LASTEXITCODE
$answer = [Text.StringBuilder]::new()
$limited = $false
$retry = ''
foreach ($message in $messages) {
    if ($message -isnot [Management.Automation.InformationRecord]) {
        [void]$answer.Append([string]$message)
        continue
    }
    $line = [string]$message.MessageData
    if ($Diagnostics) { $line }
    if ($line -match "you've hit your usage limit|usage_limit_reached") {
        $limited = $true
        if ($line -match 'try again at (\d{1,2}:\d{2}\s*(?:AM|PM)?)') { $retry = " Try again at $($Matches[1].Trim())." }
    }
}
if ($exitCode -ne 0 -and $limited) {
    "Account usage limit reached.$retry"
    return
}
if ($exitCode -ne 0) { throw "Codex exec failed ($exitCode). Run CodexDevice.ps1 -Diagnostics for details." }
if ($answer.ToString().Trim() -cne '2413') { throw 'Unexpected response to the arithmetic check.' }
'PASS authenticated Codex exec returned 2413'
