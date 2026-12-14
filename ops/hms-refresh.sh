#!/usr/bin/env bash
set -euo pipefail

grep_bin="@grep_bin@"
awk_bin="@awk_bin@"
curl_bin="@curl_bin@"
jq_bin="@jq_bin@"
nix_bin="@nix_bin@"
nix_prefetch_url_bin="@nix_prefetch_url_bin@"

pending_tmp=""
trap 'if [ -n "$pending_tmp" ]; then rm -f -- "$pending_tmp"; fi' EXIT

# Refresh NVIDIA driver metadata; application source pins are maintained manually.
if [ ! -x "$curl_bin" ] || [ ! -x "$jq_bin" ]; then
  echo "[hms] required source refresh tools are unavailable" >&2
  exit 1
fi

update_nvidia_metadata() {
  if [ ! -r /proc/driver/nvidia/version ]; then
    return 0
  fi

  local current_version=""
  # shellcheck disable=SC2016
  current_version="$($awk_bin '{for (i=1; i<=NF; i++) if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+$/) {print $i; exit}}' /proc/driver/nvidia/version)"

  # Read existing driver.json if present.
  local stored_version="" stored_hash=""
  if [ -f nvidia/driver.json ]; then
    stored_version="$("$jq_bin" -r '.version // empty' nvidia/driver.json 2>/dev/null || true)"
    stored_hash="$("$jq_bin" -r '.hash // empty' nvidia/driver.json 2>/dev/null || true)"
  fi

  # Decide whether a hash refresh is needed WITHOUT mutating any file yet.
  local needs_hash_update=0
  if [ -z "$stored_version" ] || [ "$stored_version" != "$current_version" ]; then
    needs_hash_update=1
  elif [ -z "$stored_hash" ] || ! printf '%s\n' "$stored_hash" | "$grep_bin" -Eq '^sha256-[A-Za-z0-9+/=]+$'; then
    needs_hash_update=1
  fi

  if [ "$needs_hash_update" -eq 0 ]; then
    return 0
  fi

  if [ -z "$current_version" ]; then
    echo "[hms] unable to parse NVIDIA version for hash update" >&2
    exit 1
  fi

  # Prefetch + validate the hash BEFORE writing driver.json.
  local nvidia_url="https://download.nvidia.com/XFree86/Linux-x86_64/$current_version/NVIDIA-Linux-x86_64-$current_version.run"
  # CUDA-repository drivers may be published only in NVIDIA's data center
  # channel. A missing desktop release is not a missing driver version.
  local nvidia_status=""
  nvidia_status="$("$curl_bin" --head --location --silent --show-error --output /dev/null --write-out '%{http_code}' "$nvidia_url")"
  if [ "$nvidia_status" = 404 ]; then
    nvidia_url="https://us.download.nvidia.com/tesla/$current_version/NVIDIA-Linux-x86_64-$current_version.run"
    echo "[hms] NVIDIA $current_version uses the official data center download"
  fi
  local nvidia_hash=""
  local nvidia_hash_base32=""
  nvidia_hash_base32="$("$nix_prefetch_url_bin" "$nvidia_url")"
  nvidia_hash="$("$nix_bin" hash to-sri --type sha256 "$nvidia_hash_base32")"
  if ! printf '%s\n' "$nvidia_hash" | "$grep_bin" -Eq '^sha256-[A-Za-z0-9+/=]+$'; then
    echo "[hms] invalid NVIDIA source hash for $current_version: ${nvidia_hash:-empty}" >&2
    exit 1
  fi

  # Atomic write: build JSON with jq, write to tmp, then mv.
  local driver_tmp=""
  driver_tmp="$(mktemp nvidia/driver.json.XXXXXX)"
  pending_tmp="$driver_tmp"
  "$jq_bin" -n \
    --arg version "$current_version" \
    --arg hash "$nvidia_hash" \
    --arg procVersion "$(cat /proc/driver/nvidia/version)" \
    '{ version: $version, hash: $hash, procVersion: $procVersion }' \
    > "$driver_tmp"
  mv "$driver_tmp" nvidia/driver.json
  pending_tmp=""
  echo "[hms] nvidia metadata updated for $current_version"
}

export NIX_SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
export SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem

update_nvidia_metadata

# Decoupled: this refresher only regenerates source pins. Activation is a
# separate, explicit step (the updater must never switch — see `nix run .#update`
# vs. the switch composed by the hmu wrapper). Keeping refresh pure is what makes
# `nix run .#update` a safe, reviewable primitive that can't clobber-then-apply.
echo "[hms] source pins refreshed. Review 'git diff', then apply with hms."
