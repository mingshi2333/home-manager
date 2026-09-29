{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.element-desktop;
  name = "element-desktop";
  platform = "wayland";
  compatibility = {
    health = "healthy";
    notes = [ "Electron Wayland launch path is explicitly declared for this host." ];
  };
  desktopName = "element-desktop (nixGL)";
  comment = "element-desktop (nixGL)";
  categories = [
    "Network"
    "InstantMessaging"
  ];
  icon = "element-desktop";
}
