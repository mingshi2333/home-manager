#!/usr/bin/env bash
set -euo pipefail
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
refresh_script=${1:-"$repo_root/ops/desktop-refresh.sh"}
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
test_home="$test_dir/home with spaces"
profile="$test_dir/profile-one"
mkdir -p "$profile/share/applications" "$test_home/.local/share/applications" "$test_dir/bin"
ln -s "$profile" "$test_home/.nix-profile"
profile_apps="$test_home/.nix-profile/share/applications"
local_apps="$test_home/.local/share/applications"
for name in owned conflict foreign 'app with spaces'; do
  printf '[Desktop Entry]\nName=%s\n' "$name" > "$profile_apps/$name.desktop"
done
printf 'user content\n' > "$local_apps/conflict.desktop"
printf 'custom variant\n' > "$local_apps/owned-custom.desktop"
printf 'foreign content\n' > "$test_dir/foreign.desktop"
ln -s "$test_dir/foreign.desktop" "$local_apps/foreign.desktop"
ln -s "$profile_apps/deleted.desktop" "$local_apps/orphan.desktop"
ln -s "$test_dir/missing.desktop" "$local_apps/foreign-orphan.desktop"
printf '#!%s\n' "$BASH" > "$test_dir/bin/update-desktop-database"
cat >> "$test_dir/bin/update-desktop-database" <<'SH'
printf '%s\n' "$*" >> "$HM_DESKTOP_TRACE"
SH
chmod +x "$test_dir/bin/update-desktop-database"
printf '#!%s\nexit 0\n' "$BASH" > "$test_dir/bin/kbuildsycoca6"
chmod +x "$test_dir/bin/kbuildsycoca6"
export HM_DESKTOP_TRACE="$test_dir/cache-trace"
export PATH="$test_dir/bin:$PATH"
run_refresh() { bash "$refresh_script" "$test_home" "$test_home/Downloads/nix" '/test/data'; }

HM_DESKTOP_DRY_RUN=1 run_refresh
test -L "$local_apps/orphan.desktop"
test ! -e "$local_apps/owned.desktop"
test ! -e "$test_home/.cache"
test ! -e "$test_home/Downloads"
test ! -e "$HM_DESKTOP_TRACE"

run_refresh
test ! -L "$local_apps/orphan.desktop"
test -L "$local_apps/foreign-orphan.desktop"
test "$(<"$local_apps/conflict.desktop")" = 'user content'
test "$(<"$local_apps/owned-custom.desktop")" = 'custom variant'
test "$(readlink "$local_apps/foreign.desktop")" = "$test_dir/foreign.desktop"
test "$(readlink "$local_apps/app with spaces.desktop")" = "$profile_apps/app with spaces.desktop"
test "$(readlink "$local_apps/owned.desktop")" = "$profile_apps/owned.desktop"
test "$(wc -l < "$HM_DESKTOP_TRACE")" -eq 1
link_mtime=$(stat -c %Y "$local_apps/owned.desktop")
state_mtime=$(stat -c %Y "$test_home/.cache/home-manager/desktop-profile")
run_refresh
test "$(stat -c %Y "$local_apps/owned.desktop")" = "$link_mtime"
test "$(stat -c %Y "$test_home/.cache/home-manager/desktop-profile")" = "$state_mtime"
test "$(wc -l < "$HM_DESKTOP_TRACE")" -eq 1

# A new profile must refresh caches even when exported link paths are stable.
cp -r "$profile" "$test_dir/profile-two"
ln -sfnT "$test_dir/profile-two" "$test_home/.nix-profile"
run_refresh
test "$(wc -l < "$HM_DESKTOP_TRACE")" -eq 2
echo 'desktop refresh checks passed'
