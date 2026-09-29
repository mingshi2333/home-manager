{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.anki;
  platform = "xcb";
  # QtWebEngine's RhiGpuInfo GPU-vendor probe spins up a Qt Vulkan instance
  # that dlopens the NVIDIA Vulkan ICD and SIGSEGVs in its constructor;
  # disableVulkan points the loader at a nonexistent manifest so
  # QVulkanInstance::create() fails gracefully. OpenGL (GLX/EGL) unaffected.
  disableVulkan = true;
  compatibility = {
    health = "healthy";
    notes = [
      "Qt6 + QtWebEngine flashcard app wrapped with nixGL on Fedora KDE Wayland; pinned to XWayland (xcb) like the other Qt desktop apps. Disables Vulkan ICD discovery via VK_DRIVER_FILES after QtWebEngine's RhiGpuInfo vendor probe crashed in the NVIDIA Vulkan ICD on startup. Runtime-validated 2026-07-01: launch + 15s survival, no coredump."
    ];
  };
  desktopName = "Anki (nixGL)";
  comment = "Spaced-repetition flashcards (nixGL)";
  categories = [
    "Education"
    "Languages"
  ];
  icon = "anki";
  mimeTypes = [
    "application/x-apkg"
    "application/x-colpkg"
    "application/x-ankiaddon"
  ];
  execArgs = "%f";
}
