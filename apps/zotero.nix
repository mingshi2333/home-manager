{
  config,
  pkgs,
  standardApp,
  ...
}:
standardApp {
  # Upstream nixpkgs Zotero currently pulls EOL Firefox ESR 140 (marked insecure
  # and uncached on Hydra). Track the official release bundle in sources/zotero.json,
  # refreshed automatically by `hmu` / `nix run .#update`.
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
