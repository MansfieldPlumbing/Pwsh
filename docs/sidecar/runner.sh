#!/usr/bin/env bash
set -eu
: "${OUT:?Source the job env first}"
case "$1" in M0|M1|M2|M3) stage=$1 ;; *) exit 2 ;; esac
tests=(ConsoleTerminal ConsoleTabs ConsoleInput WorkspaceProfiles)
if [[ "${OUT##*/}" == rotation ]]; then tests+=(NativeRecreation); fi
if [[ "$stage" != M0 ]]; then
  case "${OUT##*/}" in rotation) tests+=(RotationContract) ;; settings) tests+=(SettingsNavigation) ;; colors) tests+=(ConsoleSchemeIsolation) ;; graphics) tests+=(GraphicsCapabilities) ;; cube) tests+=(PixelViewport) ;; *) exit 2 ;; esac
fi
bad=0
log="$OUT/$stage.log"
{
  git rev-parse HEAD
  pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
  for t in "${tests[@]}"; do
    echo "Running tools/Test-$t.ps1"
    rc=0
    timeout 120s pwsh -NoLogo -NoProfile -NonInteractive -File "tools/Test-$t.ps1" || rc=$?
    echo "$t exit=$rc"
    if [[ $rc != 0 ]]; then bad=1; fi
  done
} > "$log" 2>&1
cat "$log"
exit "$bad"
