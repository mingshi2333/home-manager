#!/usr/bin/env bash
# Export profile launchers without claiming ownership of user-created files.
set -euo pipefail

if [[ $# != 3 ]]; then
  echo 'usage: desktop-refresh HOME WORKING_DIRECTORY XDG_DATA_DIRS' >&2
  exit 2
fi
home_dir=$1
working_dir=$2
data_dirs=$3
profile_apps="$home_dir/.nix-profile/share/applications"
local_apps="$home_dir/.local/share/applications"
state_dir="$home_dir/.cache/home-manager"
state_file="$state_dir/desktop-profile"
changed=0

# Also support direct diagnostic use; activation normally suppresses the whole
# helper through Home Manager's run function during a dry run.
if [[ -n ${DRY_RUN_CMD:-} || ${HM_DESKTOP_DRY_RUN:-0} == 1 ]]; then
  printf 'Would refresh Home Manager desktop links in %s\n' "$local_apps"
  exit 0
fi

mkdir -p -- "$working_dir" "$local_apps"
shopt -s nullglob
for desktop in "$local_apps"/*.desktop; do
  [[ -L $desktop ]] || continue
  [[ -e $desktop ]] && continue
  case "$(readlink -- "$desktop")" in
    "$profile_apps/"*)
      rm -- "$desktop"
      changed=1
      ;;
  esac
done

for desktop in "$profile_apps"/*.desktop; do
  [[ -f $desktop ]] || continue
  local_link="$local_apps/${desktop##*/}"
  if [[ -e $local_link || -L $local_link ]]; then
    if [[ -L $local_link ]]; then
      target=$(readlink -- "$local_link")
      [[ $target == "$desktop" ]] && continue
      case "$target" in
        "$profile_apps/"*) ;;
        *)
          printf '[desktop] Preserving user launcher: %s\n' "$local_link" >&2
          continue
          ;;
      esac
    else
      printf '[desktop] Preserving user launcher: %s\n' "$local_link" >&2
      continue
    fi
    ln -sfnT -- "$desktop" "$local_link"
  else
    ln -s -- "$desktop" "$local_link"
  fi
  changed=1
done

# Link paths stay stable across switches. Track the resolved profile as well,
# so a new generation refreshes caches even when no link needs replacing.
profile_id=$(readlink -f -- "$home_dir/.nix-profile" || true)
if (( changed )) || ! cmp -s "$state_file" <(printf '%s\n' "$profile_id" "$data_dirs"); then
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$local_apps" 2>/dev/null || true
  fi
  if command -v kbuildsycoca6 >/dev/null 2>&1; then
    XDG_DATA_DIRS="$data_dirs" kbuildsycoca6 2>/dev/null || true
  elif command -v kbuildsycoca5 >/dev/null 2>&1; then
    XDG_DATA_DIRS="$data_dirs" kbuildsycoca5 2>/dev/null || true
  fi
  mkdir -p -- "$state_dir"
  printf '%s\n' "$profile_id" "$data_dirs" > "$state_file"
fi
