{
  config,
  pkgs,
  standardApp,
  ...
}:
standardApp {
  pkg = pkgs.zotero;
  platform = "x11";
  extraEnv = {
    GTK_IM_MODULE_FILE = "${config.home.homeDirectory}/.nix-profile/etc/gtk-3.0/immodules.cache";
  };
  compatibility = {
    health = "affected";
    notes = [ "Startup instability remains unresolved on Fedora KDE Wayland." ];
  };
  desktopName = "Zotero (nixGL)";
  comment = "Zotero (nixGL)";
  categories = [
    "Office"
    "Utility"
  ];
  icon = "zotero";
}
