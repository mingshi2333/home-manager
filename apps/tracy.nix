{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.tracy;
  platform = "x11";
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
