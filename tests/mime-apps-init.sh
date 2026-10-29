#!/usr/bin/env bash
set -euo pipefail

initializer=${1:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/ops/mime-apps-init.sh}
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
defaults="$test_dir/defaults.list"
printf '[Default Applications]\napplication/pdf=baseline.desktop;\n' > "$defaults"
chmod 444 "$defaults"
target="$test_dir/config with spaces/mimeapps.list"

bash "$initializer" "$defaults" "$target"
test -f "$target"
test ! -L "$target"
test -w "$target"
cmp "$defaults" "$target"

# GUI edits survive switches and rollbacks even when the defaults change.
printf '[Default Applications]\napplication/pdf=user.desktop;\n' > "$target"
cp "$target" "$test_dir/user-choice"
bash "$initializer" "$defaults" "$target"
cmp "$test_dir/user-choice" "$target"

foreign="$test_dir/foreign.list"
cp "$target" "$foreign"
rm -- "$target"
ln -s "$foreign" "$target"
bash "$initializer" "$defaults" "$target"
test "$(readlink "$target")" = "$foreign"
cmp "$test_dir/user-choice" "$foreign"

rm -- "$target"
ln -s "$test_dir/not-created" "$target"
bash "$initializer" "$defaults" "$target"
test "$(readlink "$target")" = "$test_dir/not-created"
test ! -e "$test_dir/not-created"

rm -- "$target"
mkdir "$target"
bash "$initializer" "$defaults" "$target"
test -d "$target"
rmdir "$target"

# The activation's run wrapper must suppress even first-time initialization.
run() { :; }
run bash "$initializer" "$defaults" "$target"
test ! -e "$target"

# Initial seeding is race-safe: a desktop write that wins publication is kept.
mkdir "$test_dir/bin"
ln_bin=$(command -v ln)
export HM_MIME_REAL_LN="$ln_bin"
export HM_MIME_RACE_TARGET="$target"
{
  printf '#!%s\n' "$(command -v bash)"
  printf '%s\n' 'printf "desktop won\n" > "$HM_MIME_RACE_TARGET"' \
    'exec "$HM_MIME_REAL_LN" "$@"'
} > "$test_dir/bin/ln"
chmod +x "$test_dir/bin/ln"
PATH="$test_dir/bin:$PATH" bash "$initializer" "$defaults" "$target"
test "$(<"$target")" = 'desktop won'
test -z "$(find "$(dirname "$target")" -name '.mimeapps.list.*' -print)"

echo 'writable MIME initialization checks passed'
