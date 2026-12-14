{ pkgs, standardApp, ... }:
standardApp {
  pkg = import ../packages/tracy.nix { inherit pkgs; };
  platform = "x11";
  # GLFW 3.4 follows this hint even when both display backends are available.
  # Scope it to this launcher; the KDE desktop session remains Wayland.
  extraEnv.XDG_SESSION_TYPE = "x11";
  compatibility = {
    health = "healthy";
    notes = [ "XWayland mode is currently the expected stable path." ];
  };
  desktopName = "Tracy Profiler (nixGL)";
  comment = "Real-time frame profiler (nixGL)";
  categories = [
    "Development"
    "Debugger"
    "Profiling"
  ];
  icon = "tracy";
}
