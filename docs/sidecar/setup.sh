#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in settings|colors|rotation|graphics|cube) job=$1 ;; *) echo 'Expected settings, rotation, colors graphics or cube'; exit 2 ;; esac
root=$PWD
out="$root/public/pwsh/$job"
priv="$HOME/.local/share/pwsh-study/$job"
base=abd4e0049da60d67c3e09adc972edac8e0f2bc97
mkdir -p "$out" "$priv"
case "$priv/" in "$root/public/"*) exit 2 ;; esac
case "$(uname -m)" in
  x86_64) arch=x64; sum=c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb ;;
  aarch64|arm64) arch=arm64; sum=e59c89776eaa59790d44b3edd14277435225ab08b6e7603763101b89de83d935 ;;
  *) echo 'Unsupported architecture'; exit 2 ;;
esac
runtime="$priv/7.7.0-$arch"
if [[ ! -x "$runtime/pwsh" ]]; then
  mkdir -p "$runtime"
  curl -fLsS --retry 3 "https://github.com/PowerShell/PowerShell/releases/download/v7.7.0/powershell-7.7.0-linux-$arch.tar.gz" -o "$priv/release.tgz"
  echo "$sum  $priv/release.tgz" | sha256sum -c -
  tar -xzf "$priv/release.tgz" -C "$runtime"
  chmod +x "$runtime/pwsh"
fi
"$runtime/pwsh" -NoProfile -NonInteractive -Command 'if ($PSVersionTable.PSVersion.ToString() -cne "7.7.0") { exit 2 }; $PSVersionTable.PSVersion.ToString()'
unset GIT_DIR GIT_WORK_TREE
if [[ ! -e "$priv/repo/.git/HEAD" ]]; then
  git init -q "$priv/repo"
  export GIT_DIR="$priv/repo/.git"
  git remote add origin https://github.com/MansfieldPlumbing/Pwsh.git
  GIT_TERMINAL_PROMPT=0 git fetch --depth=1 origin "$base"
  git update-ref HEAD "$base"
fi
export GIT_DIR="$priv/repo/.git" GIT_WORK_TREE="$out/Pwsh"
[[ "$(git rev-parse HEAD)" == "$base" ]]
if [[ ! -e "$GIT_WORK_TREE" ]]; then
  mkdir "$GIT_WORK_TREE"
  git read-tree HEAD
  git checkout-index --all
fi
test -f "$GIT_WORK_TREE/modules/Console.psm1"
printf 'export PATH=%q:$PATH GIT_DIR=%q GIT_WORK_TREE=%q OUT=%q\ncd "$GIT_WORK_TREE"\n' "$runtime" "$GIT_DIR" "$GIT_WORK_TREE" "$out" > "$priv/env"
git status --short --branch
