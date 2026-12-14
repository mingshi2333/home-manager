#!/usr/bin/env bash
# Reuse CI's single configuration snapshot; focused scripts still work alone.
set -euo pipefail
hmTestRepoRoot=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
hm_load_config() {
  if [[ -n ${HM_TEST_SNAPSHOT_FILE:-} ]]; then
    HM_TEST_SNAPSHOT_JSON=$(<"$HM_TEST_SNAPSHOT_FILE")
  else
    HM_TEST_SNAPSHOT_JSON=$(
      cd "$hmTestRepoRoot"
      nix eval --no-write-lock-file --json .#lib.validation.mingshi
    )
  fi
  jq -e 'type == "object" and has("nixgl") and has("home") and has("maintenance")' \
    <<<"$HM_TEST_SNAPSHOT_JSON" >/dev/null
}
hm_config_json() { jq -c "$1" <<<"$HM_TEST_SNAPSHOT_JSON"; }
hm_config_raw() { jq -r "$1" <<<"$HM_TEST_SNAPSHOT_JSON"; }
hm_load_config
