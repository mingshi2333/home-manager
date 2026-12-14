#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=tests/config-eval-lib.sh
source "$repo_root/tests/config-eval-lib.sh"
enabled_apps_json=$(hm_config_json .nixgl.enabledApps)
inventory_json=$(hm_config_json .nixgl.appInventory)
policies_json=$(hm_config_json .nixgl.compatibilityPolicies)
fcitx_env_json=$(hm_config_json .nixgl.fcitxEnv)
electron_profiles_json=$(hm_config_json .nixgl.electronRepairProfiles)
session_variables_json=$(hm_config_json .home.sessionVariables)

enabled_count=$(jq 'length' <<<"$enabled_apps_json")
inventory_count=$(jq 'keys | length' <<<"$inventory_json")
policy_count=$(jq 'keys | length' <<<"$policies_json")

if (( inventory_count < enabled_count )); then
  echo "inventory does not cover the full wrapped GUI catalog" >&2
  exit 1
fi

if (( inventory_count != policy_count )); then
  echo "inventory and compatibility policy exports diverged" >&2
  exit 1
fi

missing_enabled=$(jq -n \
  --argjson enabled "$enabled_apps_json" \
  --argjson inventory "$inventory_json" \
  '$enabled - ($inventory | keys)')

if [[ $(jq 'length' <<<"$missing_enabled") -ne 0 ]]; then
  echo "inventory is missing enabled apps: $(jq -r 'join(", ")' <<<"$missing_enabled")" >&2
  exit 1
fi

invalid_health=$(jq '[to_entries[] | select(.value.health | IN("affected", "suspected", "healthy", "unknown") | not) | .key]' <<<"$inventory_json")

if [[ $(jq 'length' <<<"$invalid_health") -ne 0 ]]; then
  echo "inventory exports invalid health states for: $(jq -r 'join(", ")' <<<"$invalid_health")" >&2
  exit 1
fi

wechat_platform=$(jq -r '.wechat.platform' <<<"$policies_json")
if [[ "$wechat_platform" != "x11" ]]; then
  echo "wechat policy did not export the upstream-supported x11 platform" >&2
  exit 1
fi

bluemail_platform=$(jq -r '.bluemail.platform' <<<"$policies_json")
if [[ "$bluemail_platform" != "x11" ]]; then
  echo "bluemail policy did not export expected safe x11 platform" >&2
  exit 1
fi

bluemail_vulkan_driver=$(jq -r '.bluemail.extraEnv.VK_DRIVER_FILES' <<<"$policies_json")
if [[ "$bluemail_vulkan_driver" != "/run/nonexistent/bluemail-disable-vulkan-driver.json" ]]; then
  echo "bluemail policy did not export expected VK_DRIVER_FILES guard" >&2
  exit 1
fi

if ! jq -e '.tracy.platform == "x11" and .tracy.extraEnv.XDG_SESSION_TYPE == "x11"' \
  <<<"$policies_json" >/dev/null; then
  echo "tracy must select its GLFW X11 backend in the app-local environment" >&2
  exit 1
fi

if jq -e 'has("XDG_SESSION_TYPE")' <<<"$session_variables_json" >/dev/null; then
  echo "Tracy's backend hint must not override the whole desktop session" >&2
  exit 1
fi

zotero_platform=$(jq -r '.zotero.platform' <<<"$policies_json")
if [[ "$zotero_platform" != "x11" ]]; then
  echo "zotero policy did not export expected x11 platform" >&2
  exit 1
fi

if [[ $(jq -r '.zotero.extraEnv.MOZ_ENABLE_WAYLAND' <<<"$policies_json") != 0 ]]; then
  echo "zotero policy must select Gecko's XWayland backend explicitly" >&2
  exit 1
fi

zotero_im_module=$(jq -r '.zotero.extraEnv.GTK_IM_MODULE_FILE' <<<"$policies_json")
if [[ "$zotero_im_module" != "/home/mingshi/.nix-profile/etc/gtk-3.0/immodules.cache" ]]; then
  echo "zotero policy did not export expected GTK_IM_MODULE_FILE override" >&2
  exit 1
fi

policy_global_env_leaks=$(jq '[to_entries[] | select((.value.extraEnv | has("GTK_USE_PORTAL")) or (.value.extraEnv | has("NIXOS_XDG_OPEN_USE_PORTAL")) or (.value.extraEnv | has("XMODIFIERS")) or (.value.extraEnv | has("GTK_IM_MODULE")) or (.value.extraEnv | has("QT_IM_MODULE"))) | .key]' <<<"$policies_json")

if [[ $(jq 'length' <<<"$policy_global_env_leaks") -ne 0 ]]; then
  echo "compatibility policies leaked session-global environment ownership for: $(jq -r 'join(", ")' <<<"$policy_global_env_leaks")" >&2
  exit 1
fi

policy_electron_env=$(jq '[to_entries[] | select((.value.extraEnv | has("ELECTRON_OZONE_PLATFORM_HINT")) or (.value.extraEnv | has("NIXOS_OZONE_WL"))) | .key]' <<<"$policies_json")
if [[ $(jq 'length' <<<"$policy_electron_env") -lt 2 ]]; then
  echo "profile-aware compatibility policies should export per-profile Electron backend env" >&2
  exit 1
fi

if ! jq -e '.["xwayland-safe"].platform == "x11" and .["wayland-test"].platform == "wayland"' <<<"$electron_profiles_json" >/dev/null; then
  echo "electron repair profile catalog is missing expected safe/test presets" >&2
  exit 1
fi

if jq -e 'has("ELECTRON_OZONE_PLATFORM_HINT") or has("NIXOS_OZONE_WL")' <<<"$session_variables_json" >/dev/null; then
  echo "session variables still force a global Electron backend" >&2
  exit 1
fi

if rg -n 'ELECTRON_OZONE_PLATFORM_HINT|NIXOS_OZONE_WL' "$repo_root/modules/environment.nix" >/dev/null; then
  echo "modules/environment.nix still owns global Electron backend forcing" >&2
  exit 1
fi

if ! jq -e 'type == "object" and has("GTK_IM_MODULE") and has("QT_IM_MODULE") and has("XMODIFIERS")' <<<"$fcitx_env_json" >/dev/null; then
  echo "fcitxEnv export is missing expected session-level IME variables" >&2
  exit 1
fi
