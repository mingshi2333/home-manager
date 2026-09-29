{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.koodo-reader;
  repairProfile = "xwayland-safe";
  # Electron ebook reader (replaces the removed WebKitGTK readest). Same
  # Chromium GPU Vulkan-ICD crash class as the other Electron apps — guard
  # it; in return it gets ANGLE-OpenGL hardware acceleration here, unlike
  # any WebKitGTK reader (readest/foliate) which is stuck on software.
  disableVulkan = true;
  disableChromiumVulkan = true;
  compatibility = {
    health = "healthy";
    notes = [
      "Electron ebook reader wrapped with nixGL; pinned to XWayland with the NVIDIA Vulkan-ICD guard like the other Electron catalog apps."
      "Runtime-validated 2026-07-04: launches, GPU process confirmed on the NVIDIA GPU (nvidia-smi type G, ~243 MiB VRAM) = real ANGLE-OpenGL hardware acceleration, no GL/SwiftShader errors, crash-free. The GPU-accelerated replacement for the removed software-rendered WebKitGTK readest."
    ];
  };
  desktopName = "Koodo Reader (nixGL)";
  comment = "Koodo Reader ebook reader (nixGL)";
  categories = [
    "Office"
    "Viewer"
  ];
  icon = "koodo-reader";
  # Ebook formats only. Deliberately NOT application/pdf (pinned to chromium
  # in desktop-entries.nix) — Koodo can still open PDFs via "Open With".
  mimeTypes = [
    "application/epub+zip"
    "application/x-mobipocket-ebook"
    "application/vnd.amazon.ebook"
    "application/vnd.amazon.mobi8-ebook"
    "application/x-cbz"
    "application/x-cbr"
    "application/x-cbt"
    "application/x-cb7"
    "application/x-fictionbook+xml"
  ];
  execArgs = "%U";
}
