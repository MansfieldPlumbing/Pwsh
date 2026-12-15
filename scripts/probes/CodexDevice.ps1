# Install as a private app in the separate Codex test package only.
# Open the app explicitly. Approval happens on the user's other device.
$ErrorActionPreference = 'Stop'
$null = Invoke-PwshNative codex -ArgumentList @('login','status') -Stderr Information -InformationAction SilentlyContinue
if ($LASTEXITCODE -ne 0) {
    Invoke-PwshNative codex -ArgumentList @('login','--device-auth') -Stderr Information -InformationAction Continue 6>&1 |
        ForEach-Object { [string]$_ }
    if ($LASTEXITCODE -ne 0) { throw "Device login failed ($LASTEXITCODE)." }
}
$answer = Invoke-PwshNative codex -ArgumentList @(
    'exec','--skip-git-repo-check','--ephemeral','--sandbox','read-only','-'
) -InputText 'Reply with only the result of 127 times 19. Do not use tools.' -Stderr Information -InformationAction Continue
if ($LASTEXITCODE -ne 0) { throw "Codex exec failed ($LASTEXITCODE)." }
if (($answer -join '').Trim() -cne '2413') { throw 'Unexpected response to the arithmetic check.' }
'PASS authenticated Codex exec returned 2413'
