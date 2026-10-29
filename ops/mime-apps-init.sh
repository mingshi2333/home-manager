#!/usr/bin/env bash
set -euo pipefail

defaults=$1
target=$2

# A regular file, a foreign symlink (even a dangling one), or a directory is
# user-owned. Neither a switch nor a rollback may overwrite it.
if [[ -e $target || -L $target ]]; then
  exit 0
fi

target_dir=$(dirname -- "$target")
mkdir -p -- "$target_dir"
temporary=$(mktemp "$target_dir/.mimeapps.list.XXXXXX")
trap 'rm -f -- "$temporary"' EXIT
install -m644 -- "$defaults" "$temporary"

# A hard link publishes a complete regular file, without clobbering a file
# concurrently created by the desktop. Never use a replacing rename here.
if ! ln -T -- "$temporary" "$target"; then
  [[ -e $target || -L $target ]] || exit 1
fi
