#!/usr/bin/env bash
# Shared default for build results and diagnostic logs. Source or embed this
# file; merely loading it must never create files or query the desktop folder.
hm_artifact_root() {
  local fallback=${1:-$HOME/.local/state}
  local state_home=${XDG_STATE_HOME:-$fallback}

  # XDG paths must be absolute. An invalid override must not create artifacts
  # relative to the caller's working directory (which could be the desktop).
  case "$state_home" in
    /*) ;;
    *) state_home=$fallback ;;
  esac

  printf '%s/home-manager\n' "${state_home%/}"
}
