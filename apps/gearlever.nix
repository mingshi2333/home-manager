{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.gearlever;
  gtkRenderer = "gl";
  compatibility = {
    health = "healthy";
    notes = [
      "GTK renderer override (gtkRenderer = gl) runtime-validated 2026-07-01: launch + 15s survival, no coredump."
    ];
  };
  desktopName = "Gear Lever (nixGL)";
  comment = "Manage AppImages with Gear Lever (wrapped by nixGL)";
  categories = [
    "GTK"
    "Utility"
  ];
  icon = "it.mijorus.gearlever";
  mimeTypes = [ "application/vnd.appimage" ];
  execArgs = "%U";
}
