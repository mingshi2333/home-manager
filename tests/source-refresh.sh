#!/usr/bin/env bash
# Offline behavioral checks; never touch the real source pins or host driver.
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/work/nvidia" "$test_dir/work/sources"
export REFRESH_TEST_HASH='sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='
export REFRESH_TEST_CALLS="$test_dir/prefetch-calls"

cat > "$test_dir/bin/curl" <<'SH'
#!/usr/bin/env bash
url="${!#}"
case "$url" in
  https://www.zotero.org/download/client/dl*)
    test "${REFRESH_TEST_ZOTERO_CURL_FAIL:-0}" -eq 0 || exit 22
    printf '%s' "${REFRESH_TEST_ZOTERO_URL:-}"
    ;;
  *)
    printf '%s' "${REFRESH_TEST_NVIDIA_STATUS:-200}"
    ;;
esac
SH
cat > "$test_dir/bin/nix" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$REFRESH_TEST_HASH"
SH
cat > "$test_dir/bin/prefetch" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$REFRESH_TEST_CALLS"
test "${REFRESH_TEST_PREFETCH_FAIL:-0}" -eq 0 || exit 1
if [[ "${REFRESH_TEST_NVIDIA_STATUS:-200}" == 404 && "$1" == https://download.nvidia.com/XFree86/* ]]; then
  exit 1
fi
printf 'dummy-base32\n'
SH
chmod +x "$test_dir/bin/"*
# The test also runs in Nix sandboxes without /usr/bin/env.
sed -i "1c#!$(command -v bash)" "$test_dir/bin/"*
sed \
  -e "s|@grep_bin@|$(command -v grep)|g" \
  -e "s|@awk_bin@|$(command -v awk)|g" \
  -e "s|@jq_bin@|$(command -v jq)|g" \
  -e "s|@curl_bin@|$test_dir/bin/curl|g" \
  -e "s|@nix_bin@|$test_dir/bin/nix|g" \
  -e "s|@nix_prefetch_url_bin@|$test_dir/bin/prefetch|g" \
  -e "s|/proc/driver/nvidia/version|$test_dir/absent-driver|g" \
  "$repo_root/ops/hms-refresh.sh" > "$test_dir/refresh"

run_refresh() { (cd "$test_dir/work" && bash "$test_dir/refresh"); }

# Driver updates fail before writing and skip unchanged pins.
cp "$repo_root/nvidia/driver.json" "$test_dir/work/nvidia/driver.json"
driver_sum=$(sha256sum "$test_dir/work/nvidia/driver.json")
printf 'NVRM version: NVIDIA Kernel Module 99.1.2\n' > "$test_dir/absent-driver"
export REFRESH_TEST_PREFETCH_FAIL=1
if run_refresh; then echo 'expected driver prefetch failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/nvidia/driver.json")" = "$driver_sum"
export REFRESH_TEST_PREFETCH_FAIL=0
valid_hash="$REFRESH_TEST_HASH"
export REFRESH_TEST_HASH=invalid
if run_refresh; then echo 'expected invalid driver hash failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/nvidia/driver.json")" = "$driver_sum"
export REFRESH_TEST_HASH="$valid_hash"
run_refresh
test "$(stat -c '%a' "$test_dir/work/nvidia/driver.json")" = 644
jq -e --arg hash "$valid_hash" '.version == "99.1.2" and .hash == $hash' \
  "$test_dir/work/nvidia/driver.json" >/dev/null
call_count=$(wc -l < "$REFRESH_TEST_CALLS")
run_refresh
test "$(wc -l < "$REFRESH_TEST_CALLS")" -eq "$call_count"

# A CUDA-only driver release must refresh successfully without pinning an older
# desktop version. Both metadata and idempotency still use the running version.
printf 'NVRM version: NVIDIA Kernel Module 99.1.3\n' > "$test_dir/absent-driver"
export REFRESH_TEST_NVIDIA_STATUS=404
run_refresh
jq -e --arg hash "$valid_hash" '.version == "99.1.3" and .hash == $hash' \
  "$test_dir/work/nvidia/driver.json" >/dev/null
call_count=$(wc -l < "$REFRESH_TEST_CALLS")
run_refresh
test "$(wc -l < "$REFRESH_TEST_CALLS")" -eq "$call_count"

# Zotero updates validate the resolved URL and hash before writing atomically,
# preserve existing pins on failure, and skip prefetch when unchanged.
cp "$repo_root/sources/zotero.json" "$test_dir/work/sources/zotero.json"
zotero_sum=$(sha256sum "$test_dir/work/sources/zotero.json")

export REFRESH_TEST_ZOTERO_CURL_FAIL=1
if run_refresh; then echo 'expected zotero curl failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/sources/zotero.json")" = "$zotero_sum"
export REFRESH_TEST_ZOTERO_CURL_FAIL=0

export REFRESH_TEST_ZOTERO_URL='https://evil.example.com/Zotero-99.0.0_linux-x86_64.tar.xz'
if run_refresh; then echo 'expected unexpected zotero URL failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/sources/zotero.json")" = "$zotero_sum"

export REFRESH_TEST_ZOTERO_URL='https://download.zotero.org/client/release/99.0.1/Zotero-99.0.2_linux-x86_64.tar.xz'
if run_refresh; then echo 'expected mismatched zotero version URL failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/sources/zotero.json")" = "$zotero_sum"

export REFRESH_TEST_ZOTERO_URL='https://download.zotero.org/client/release/99.0.1/Zotero-99.0.1_linux-x86_64.tar.xz'
export REFRESH_TEST_PREFETCH_FAIL=1
if run_refresh; then echo 'expected zotero prefetch failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/sources/zotero.json")" = "$zotero_sum"
export REFRESH_TEST_PREFETCH_FAIL=0

export REFRESH_TEST_HASH=invalid
if run_refresh; then echo 'expected invalid zotero hash failure' >&2; exit 1; fi
test "$(sha256sum "$test_dir/work/sources/zotero.json")" = "$zotero_sum"
export REFRESH_TEST_HASH="$valid_hash"

run_refresh
test "$(stat -c '%a' "$test_dir/work/sources/zotero.json")" = 644
jq -e --arg hash "$valid_hash" --arg url "$REFRESH_TEST_ZOTERO_URL" \
  '.version == "99.0.1" and .url == $url and .hash == $hash' \
  "$test_dir/work/sources/zotero.json" >/dev/null
call_count=$(wc -l < "$REFRESH_TEST_CALLS")
run_refresh
test "$(wc -l < "$REFRESH_TEST_CALLS")" -eq "$call_count"

echo 'source refresh behavior checks passed'
