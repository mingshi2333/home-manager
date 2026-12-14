{
  config,
  pkgs,
  standardApp,
  ...
}:
standardApp {
  # nixpkgs currently pairs Zotero's Gecko 140 scripts with Firefox ESR 153.
  # Use the fixed official bundle until those runtime versions agree upstream.
  pkg = pkgs.callPackage ../packages/zotero.nix { };
  platform = "x11";
  extraEnv = {
    MOZ_ENABLE_WAYLAND = "0";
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
