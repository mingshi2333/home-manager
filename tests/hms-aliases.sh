#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=tests/config-eval-lib.sh
source "$repo_root/tests/config-eval-lib.sh"
repository_arg=$(hm_config_raw .home.repositoryArg)
commands_json=$(hm_config_json .home.scripts)
alias_text=$(jq -r .aliases <<<"$commands_json")
hms_script_text=$(jq -r .hms <<<"$commands_json")
hmu_script_text=$(jq -r .hmu <<<"$commands_json")
hmr_script_text=$(jq -r .hmr <<<"$commands_json")
hmb_script_text=$(jq -r .hmb <<<"$commands_json")
hmgc_script_text=$(jq -r .hmgc <<<"$commands_json")
gc_script_text=$(hm_config_raw .maintenance.gcScript)

# Keep the command-surface check intentionally narrow: these aliases should
# forward to generated repo-local wrapper scripts rather than hardcoded nix binaries.

hms_alias=$(printf '%s\n' "$alias_text" | grep '^alias hms=' || true)
hmu_alias=$(printf '%s\n' "$alias_text" | grep '^alias hmu=' || true)
hmr_alias=$(printf '%s\n' "$alias_text" | grep '^alias hmr=' || true)
hmb_alias=$(printf '%s\n' "$alias_text" | grep '^alias hmb=' || true)
hmgc_alias=$(printf '%s\n' "$alias_text" | grep '^alias hmgc=' || true)

assert_alias_matches() {
  local alias_line=$1
  local pattern=$2
  local message=$3

  if ! printf '%s\n' "$alias_line" | grep -Eq "$pattern"; then
    echo "$message" >&2
    exit 1
  fi
}

for alias_name in hms hmu hmr hmb hmgc; do
  if ! printf '%s\n' "$alias_text" | grep -q "^alias ${alias_name}="; then
    echo "missing alias: ${alias_name}" >&2
    exit 1
  fi
done

assert_script_contains() {
  local script_text=$1
  local pattern=$2
  local message=$3

  if ! printf '%s\n' "$script_text" | grep -Eq "$pattern"; then
    echo "$message" >&2
    exit 1
  fi
}

assert_alias_matches \
  "$hms_alias" \
  "^alias hms='~/.local/bin/hms'$" \
  "expected hms alias to invoke the generated hms wrapper script"

assert_script_contains \
  "$hms_script_text" \
  '^exec nix run \.#home-manager -- switch --flake \. "\$@"$' \
  'expected hms to apply locked inputs and forward switch arguments'

if printf '%s\n' "$hms_script_text" | grep -Eq 'flake update|nix run \.#update'; then
  echo 'hms must not refresh source pins or update the lock file' >&2
  exit 1
fi

assert_alias_matches \
  "$hmu_alias" \
  "^alias hmu='~/.local/bin/hmu'$" \
  "expected hmu alias to invoke the generated hmu wrapper script"

assert_alias_matches \
  "$hmr_alias" \
  "^alias hmr='~/.local/bin/hmr'$" \
  "expected hmr alias to invoke the generated hmr wrapper script"

assert_alias_matches \
  "$hmb_alias" \
  "^alias hmb='~/.local/bin/hmb'$" \
  "expected hmb alias to invoke the generated hmb wrapper script"

assert_alias_matches \
  "$hmgc_alias" \
  "^alias hmgc='~/.local/bin/hmgc'$" \
  "expected hmgc alias to invoke the generated hmgc wrapper script"

assert_script_contains \
  "$hmu_script_text" \
  '^export NIX_SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle\.pem$' \
  'expected hmu wrapper script to export the Fedora CA bundle for nix HTTPS fetches'

assert_script_contains \
  "$hmu_script_text" \
  '^export SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle\.pem$' \
  'expected hmu wrapper script to export matching SSL_CERT_FILE for curl-compatible consumers'

assert_script_contains \
  "$hmr_script_text" \
  "nix run \.#home-manager -- switch --rollback --flake \." \
  'expected hmr wrapper script to use the flake-locked home-manager CLI'

# shellcheck disable=SC2016
assert_script_contains \
  "$hmb_script_text" \
  'build_dir="\$\(hm_artifact_root .*\)/build/manual"' \
  'expected hmb wrapper script to build under the XDG state directory'

if grep -Eq 'xdg-user-dir|Desktop|desktop_dir' <<<"$hmb_script_text"; then
  echo 'hmb must not look up or write to the desktop directory' >&2
  exit 1
fi

# shellcheck disable=SC2016
assert_script_contains \
  "$hmb_script_text" \
  'nix run "\$repo_dir#home-manager" -- build --flake "\$repo_dir"' \
  'expected hmb wrapper script to build the local flake from the state output directory'

assert_script_contains \
  "$hmgc_script_text" \
  '/nix/store/[^[:space:]]*-hmgc-cleanup' \
  'expected hmgc wrapper script to invoke generated cleanup script'

managed_aliases=$(printf '%s\n' "$hms_alias" "$hmu_alias" "$hmr_alias" "$hmb_alias" "$hmgc_alias")

# Execute generated helpers with a fake Nix command: assert order, argument
# forwarding, and fail-fast behavior without updating or activating anything.
helper_test_dir=$(mktemp -d)
trap 'rm -rf -- "$helper_test_dir"' EXIT
cat > "$helper_test_dir/nix" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$HM_HELPER_TRACE"
case "${HM_HELPER_FAIL:-}:$*" in
  'flake:flake update'|'refresh:run .#update') exit 42 ;;
  'switch:run .#home-manager -- switch --flake .') exit 42 ;;
  build:*) exit 42 ;;
esac
SH
chmod +x "$helper_test_dir/nix"
export HM_HELPER_TRACE="$helper_test_dir/trace"
export HM_HELPER_REPO="$helper_test_dir/test checkout"
mkdir -p "$HM_HELPER_REPO"
run_helper() {
  # CI and other checkouts may have no access to the configured host path.
  local script=${1//"$repository_arg"/'"$HM_HELPER_REPO"'}
  PATH="$helper_test_dir:$PATH" bash -c "$script" -- "${@:2}"
}
assert_trace() {
  if [[ $(<"$HM_HELPER_TRACE") != "$1" ]]; then
    echo 'unexpected Home Manager helper command sequence' >&2
    cat "$HM_HELPER_TRACE" >&2
    exit 1
  fi
}
run_helper "$hms_script_text" -n
assert_trace 'run .#home-manager -- switch --flake . -n'
: > "$HM_HELPER_TRACE"
update_trace=$'flake update\nrun .#update'
switch_trace="$update_trace"$'\nrun .#home-manager -- switch --flake .'
run_helper "$hmu_script_text"
assert_trace "$switch_trace"
for fail_stage in flake refresh switch; do
  : > "$HM_HELPER_TRACE"
  export HM_HELPER_FAIL="$fail_stage"
  status=0
  run_helper "$hmu_script_text" 2>"$helper_test_dir/error" || status=$?
  if [[ $status != 42 ]]; then
    echo "hmu must propagate the $fail_stage failure status" >&2
    exit 1
  fi
  case "$fail_stage" in
    flake) assert_trace 'flake update' ;;
    refresh) assert_trace "$update_trace" ;;
    switch)
      assert_trace "$switch_trace"
      grep -Fq 'hms -n' "$helper_test_dir/error"
      ;;
  esac
done
unset HM_HELPER_FAIL
: > "$HM_HELPER_TRACE"
for argument in -n --dry-run --unknown-option; do
  if run_helper "$hmu_script_text" "$argument"; then
    echo 'hmu must reject arguments before updating anything' >&2
    exit 1
  fi
done
test ! -s "$HM_HELPER_TRACE"
: > "$HM_HELPER_TRACE"
run_helper "$hmr_script_text" -n
assert_trace 'run .#home-manager -- switch --rollback --flake . -n'

cat > "$helper_test_dir/xdg-user-dir" <<'SH'
#!/usr/bin/env bash
echo 'unexpected desktop lookup' >> "$HM_HELPER_TRACE"
exit 1
SH
chmod +x "$helper_test_dir/xdg-user-dir"
export XDG_STATE_HOME="$helper_test_dir/state with spaces"
build_dir="$XDG_STATE_HOME/home-manager/build/manual"
mkdir -p "$build_dir" "$helper_test_dir/previous-build"
ln -s "$helper_test_dir/previous-build" "$build_dir/result"
export HM_HELPER_FAIL=build
if run_helper "$hmb_script_text"; then
  echo 'hmb must report build failures' >&2
  exit 1
fi
test "$(readlink "$build_dir/result")" = "$helper_test_dir/previous-build"
unset HM_HELPER_FAIL
: > "$HM_HELPER_TRACE"
run_helper "$hmb_script_text" -n
assert_trace "run $HM_HELPER_REPO#home-manager -- build --flake $HM_HELPER_REPO -n"
rm -- "$build_dir/result"
printf 'user-owned result\n' > "$build_dir/result"
: > "$HM_HELPER_TRACE"
if run_helper "$hmb_script_text"; then
  echo 'hmb must not replace a user-owned result file' >&2
  exit 1
fi
test "$(<"$build_dir/result")" = 'user-owned result'
test ! -s "$HM_HELPER_TRACE"
test ! -e "$helper_test_dir/Desktop"

# Inspect the generated GC body, never run GC or build the whole home just to
# read it. The integration build belongs to tests/ci.sh's explicit final tier.
if ! grep -Fq 'home-manager expire-generations "-3 days"' <<<"$gc_script_text"; then
  echo 'expected hmgc cleanup script to keep only 3 days of Home Manager generations' >&2
  exit 1
fi

if ! grep -Fq 'nix-store --optimise' <<<"$gc_script_text"; then
  echo 'expected hmgc cleanup script to optimise live Nix store paths after GC' >&2
  exit 1
fi

if printf '%s\n' "$managed_aliases" | grep -Eq '/nix/store/[^[:space:]\"'"'"']*-nix-[^/]+/bin/nix( |$)'; then
  echo "home-manager helper aliases still hardcode a nix binary from pkgs" >&2
  exit 1
fi

if printf '%s\n' "$managed_aliases" | grep -Eq '/nix/store/[^[:space:]\"'"'"']*-nix-[^/]+/bin/nix-prefetch-url'; then
  echo "home-manager helper aliases still hardcode nix-prefetch-url from pkgs" >&2
  exit 1
fi
