#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

# shellcheck source=tests/config-eval-lib.sh
source "$repo_root/tests/config-eval-lib.sh"
download_dir=$(hm_config_raw .desktop.downloadDirectory)
expected_working_dir="${download_dir}/nix"
nixgl_entries_json=$(hm_config_json .nixgl.desktopEntries)

if ! jq -e --arg path "$expected_working_dir" \
  'to_entries | all(.value.settings.Path == $path)' \
  <<<"$nixgl_entries_json" >/dev/null; then
  echo "expected every nixGL desktop entry to default Path to ${expected_working_dir}" >&2
  exit 1
fi
