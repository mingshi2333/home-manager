#!/usr/bin/env bash
# CI-safe test tiers. Run from the repo root (or via `nix run .#test`).
#
# Excludes the live-desktop tests, which need a running Wayland/KDE session and
# must never run headless: session-validation.sh and session-launch-capture.sh.
set -euo pipefail

cd "$(dirname "$0")/.."

eval_only=0
if [[ ${1:-} == --eval-only ]]; then
  eval_only=1
  shift
fi
if (($#)); then
  echo 'usage: tests/ci.sh [--eval-only]' >&2
  exit 2
fi

echo "== tier A: offline boundary / source refresh tests =="
bash tests/source-refresh.sh
bash tests/desktop-refresh.sh
bash tests/artifact-locations.sh

echo "== tier B: generated configuration checks (one shared evaluation) =="
snapshot_dir=$(mktemp -d)
trap 'rm -rf -- "$snapshot_dir"' EXIT
export HM_TEST_SNAPSHOT_FILE="$snapshot_dir/config.json"
nix eval --no-write-lock-file --json .#lib.validation.mingshi > "$HM_TEST_SNAPSHOT_FILE"
bash tests/compatibility-boundary.sh
bash tests/bitwarden-autotype.sh
bash tests/desktop-working-directory.sh
bash tests/hms-aliases.sh

if ((eval_only)); then
  echo '== full activation evaluation (no home build or switch) =='
  nix eval --no-write-lock-file --raw .#homeConfigurations.mingshi.activationPackage.drvPath
  printf '\n'
else
  echo '== tier C: sandboxed checks and full home build (no switch) =='
  nix flake check --keep-going --no-write-lock-file
  nix build --keep-going --no-link --no-write-lock-file .#homeConfigurations.mingshi.activationPackage
fi

echo "All CI-safe tests passed."
