{ pkgs }:
desktopId: entry:
pkgs.makeDesktopItem {
  name = desktopId;
  desktopName = entry.name;
  genericName = entry.genericName or null;
  noDisplay = entry.noDisplay or null;
  comment = entry.comment or null;
  icon = entry.icon or null;
  type = entry.type or "Application";
  exec = entry.exec or null;
  terminal = entry.terminal or false;
  actions = entry.actions or { };
  mimeTypes = entry.mimeType or [ ];
  categories = entry.categories or [ ];
  startupNotify = entry.startupNotify or null;
  prefersNonDefaultGPU = entry.prefersNonDefaultGPU or null;
  extraConfig = entry.settings or { };
}
