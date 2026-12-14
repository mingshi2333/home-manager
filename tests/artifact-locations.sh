#!/usr/bin/env bash
# Each case intentionally isolates its environment from the next case.
# shellcheck disable=SC2030,SC2031
set -euo pipefail

repo_root=${1:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
# shellcheck source=ops/artifact-root.sh
source "$repo_root/ops/artifact-root.sh"
# shellcheck source=tests/session-validation-lib.sh
source "$repo_root/tests/session-validation-lib.sh"

(
  unset XDG_STATE_HOME
  test "$(hm_artifact_root)" = "$HOME/.local/state/home-manager"
  test "$(hm_artifact_root /tmp/configured-state)" = /tmp/configured-state/home-manager
  test "$(sv_default_output_root)" = "$HOME/.local/state/home-manager"
)
(
  export XDG_STATE_HOME='relative-state'
  test "$(hm_artifact_root)" = "$HOME/.local/state/home-manager"
  test "$(hm_artifact_root /tmp/configured-state)" = /tmp/configured-state/home-manager
  test "$(sv_default_output_root)" = "$HOME/.local/state/home-manager"
)
(
  export XDG_STATE_HOME='/tmp/hm state/'
  test "$(hm_artifact_root /tmp/configured-state)" = '/tmp/hm state/home-manager'
  test "$(sv_default_output_root)" = '/tmp/hm state/home-manager'
  case "$(sv_default_log_dir)" in
    '/tmp/hm state/home-manager/session-validation/'*) ;;
    *) echo 'diagnostic logs escaped the state directory' >&2; exit 1 ;;
  esac
)

echo 'artifact location checks passed (no desktop output)'
