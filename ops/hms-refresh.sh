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

write_json_file() {
  local target=$1
  shift
  local tmp_file=""
  tmp_file="$(mktemp "${target}.XXXXXX")"
  pending_tmp="$tmp_file"
  "$jq_bin" -n "$@" > "$tmp_file"
  chmod 0644 "$tmp_file"
  mv "$tmp_file" "$target"
  pending_tmp=""
}

# Refresh host NVIDIA driver metadata and pinned external app sources (Zotero).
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
  nvidia_hash="$("$nix_bin" hash convert --hash-algo sha256 --to sri "$nvidia_hash_base32")"
  if ! printf '%s\n' "$nvidia_hash" | "$grep_bin" -Eq '^sha256-[A-Za-z0-9+/=]+$'; then
    echo "[hms] invalid NVIDIA source hash for $current_version: ${nvidia_hash:-empty}" >&2
    exit 1
  fi

  # Atomic write: build JSON with jq, set standard permissions, then mv.
  write_json_file nvidia/driver.json \
    --arg version "$current_version" \
    --arg hash "$nvidia_hash" \
    --arg procVersion "$(cat /proc/driver/nvidia/version)" \
    '{ version: $version, hash: $hash, procVersion: $procVersion }'
  echo "[hms] nvidia metadata updated for $current_version"
}

update_zotero_metadata() {
  if [ ! -f sources/zotero.json ]; then
    return 0
  fi

  local download_endpoint="https://www.zotero.org/download/client/dl?channel=release&platform=linux-x86_64"
  local resolved_url=""
  resolved_url="$("$curl_bin" --head --location --fail --silent --show-error --output /dev/null --write-out '%{url_effective}' "$download_endpoint")"

  local current_version=""
  if [[ "$resolved_url" =~ ^https://download\.zotero\.org/client/release/([0-9]+(\.[0-9]+)+)/Zotero-([0-9]+(\.[0-9]+)+)_linux-x86_64\.tar\.xz$ ]] &&
    [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[3]}" ]; then
    current_version="${BASH_REMATCH[1]}"
  else
    echo "[hms] unexpected Zotero release URL: ${resolved_url:-empty}" >&2
    exit 1
  fi

  local stored_version="" stored_url="" stored_hash=""
  stored_version="$("$jq_bin" -r '.version // empty' sources/zotero.json 2>/dev/null || true)"
  stored_url="$("$jq_bin" -r '.url // empty' sources/zotero.json 2>/dev/null || true)"
  stored_hash="$("$jq_bin" -r '.hash // empty' sources/zotero.json 2>/dev/null || true)"

  local needs_hash_update=0
  if [ -z "$stored_version" ] || [ "$stored_version" != "$current_version" ] || [ "$stored_url" != "$resolved_url" ]; then
    needs_hash_update=1
  elif [ -z "$stored_hash" ] || ! printf '%s\n' "$stored_hash" | "$grep_bin" -Eq '^sha256-[A-Za-z0-9+/=]+$'; then
    needs_hash_update=1
  fi

  if [ "$needs_hash_update" -eq 0 ]; then
    return 0
  fi

  local zotero_hash_base32="" zotero_hash=""
  zotero_hash_base32="$("$nix_prefetch_url_bin" "$resolved_url")"
  zotero_hash="$("$nix_bin" hash convert --hash-algo sha256 --to sri "$zotero_hash_base32")"
  if ! printf '%s\n' "$zotero_hash" | "$grep_bin" -Eq '^sha256-[A-Za-z0-9+/=]+$'; then
    echo "[hms] invalid Zotero source hash for $current_version: ${zotero_hash:-empty}" >&2
    exit 1
  fi

  write_json_file sources/zotero.json \
    --arg version "$current_version" \
    --arg url "$resolved_url" \
    --arg hash "$zotero_hash" \
    '{ version: $version, url: $url, hash: $hash }'
  echo "[hms] zotero metadata updated for $current_version"
}

export NIX_SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
export SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem

update_nvidia_metadata
update_zotero_metadata

# The caller decides whether to switch. hmu does so automatically.
echo "[hms] source metadata check complete."
