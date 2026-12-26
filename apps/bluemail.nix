{ pkgs, standardApp, ... }:
standardApp {
  pkg = import ../packages/bluemail.nix { inherit pkgs; };
  repairProfile = "xwayland-safe";
  disableVulkan = true;
  disableChromiumVulkan = true;
  compatibility = {
    health = "healthy";
    notes = [
      "Electron email client wrapped with nixGL; pinned to XWayland with NVIDIA Vulkan guard; patched via packages/bluemail.nix for Linux notification sounds."
    ];
  };
  desktopName = "BlueMail (nixGL)";
  comment = "Cross platform email and calendar app, with AI features and a modern design";
  categories = [
    "Office"
    "Network"
    "Email"
  ];
  icon = "bluemail";
  mimeTypes = [
    "x-scheme-handler/me.blueone.linux"
    "x-scheme-handler/mailto"
    "x-scheme-handler/bluemail-notif"
  ];
  execArgs = "%U";
}
