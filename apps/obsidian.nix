{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.obsidian;
  repairProfile = "xwayland-safe";
  # Electron on this NVIDIA host hits the same Chromium GPU Vulkan-ICD crash
  # class as tradingview/claude — guard it preemptively (zero-cost for
  # GL-rendered Electron).
  disableVulkan = true;
  disableChromiumVulkan = true;
  compatibility = {
    health = "healthy";
    notes = [
      "Electron note-taking app wrapped with nixGL; pinned to XWayland with the NVIDIA Vulkan-ICD guard like the other Electron catalog apps."
      "GPU acceleration AUTHORITATIVELY CONFIRMED 2026-07-03 via getGPUFeatureStatus / chrome://gpu through the full nixGL stack: active GL_RENDERER = ANGLE-OpenGL over NVIDIA 595.71.05; Canvas/Compositing/Rasterization/WebGL/WebGPU/VideoDecode all hardware-accelerated (a --disable-gpu control flips the whole map to software, proving it genuine)."
      "The recurring 'MESA-LOADER: failed to open /run/opengl-driver/lib/gbm/dri_gbm.so' line is purely COSMETIC: nixpkgs mesa-libgbm bakes in that NixOS-only backend path (absent on Fedora), so Chromium's GBM native-buffer PROBE misses — it never touches the ANGLE-OpenGL render path. Rejected fixes: --use-gl=desktop (GPU fatals), --disable-gpu (kills accel), --render-node-override (redundant no-op, single render node), --ozone-platform=wayland (fights the XWayland/fcitx pin + Vulkan guard). Only lever that would silence the line: extraEnv GBM_BACKENDS_PATH=/usr/lib64/gbm — deliberately NOT applied, the warning is harmless."
      "Why disableVulkan/disableChromiumVulkan and NOT the Vulkan backend: tested 2026-07-03 with --use-angle=vulkan + --enable-features=Vulkan and no guard — ANGLE briefly enumerates a Vulkan 1.4.329 device on the RTX 4060 but the GPU process then SIGSEGVs (exit 139) 3x in a row, Chromium's 3-strikes disables the GPU, and gpu_compositing falls back to disabled_software. nixGL's NVIDIA Vulkan ICD is broken here; ANGLE-OpenGL is the only stable hardware path. Keep Vulkan disabled."
    ];
  };
  desktopName = "Obsidian (nixGL)";
  comment = "Obsidian knowledge base (nixGL)";
  categories = [
    "Office"
    "Utility"
  ];
  icon = "obsidian";
  mimeTypes = [ "x-scheme-handler/obsidian" ];
  execArgs = "%u";
}
