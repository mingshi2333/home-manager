{ pkgs, standardApp, ... }:
standardApp {
  pkg = pkgs.telegram-desktop;
  name = "org.telegram.desktop";
  binary = "Telegram";
  extraEnv = {
    QT_QPA_PLATFORM = "xcb";
    QTWEBENGINE_DISABLE_SANDBOX = "1";
    WEBKIT_DISABLE_DMABUF_RENDERER = "1";
  };
  compatibility = {
    health = "suspected";
    notes = [
      "Official tdesktop from nixpkgs; replaced AyuGram 2026-07-18. Keeps the env pinning AyuGram used (shared codebase): XWayland + WebKit without DMABUF to reduce surfaceless EGL aborts."
      "Autostarts at login (tray via -startintray) through the autostart entry in modules/desktop-entries.nix."
    ];
  };
  aliases = [
    "Telegram"
    "telegram"
    "telegram-desktop"
  ];
  desktopName = "Telegram Desktop";
  comment = "Telegram Desktop (nixGL)";
  categories = [
    "Network"
    "InstantMessaging"
  ];
  icon = "org.telegram.desktop";
  mimeTypes = [
    "x-scheme-handler/tg"
    "x-scheme-handler/tonsite"
  ];
  execArgs = "-- %u";
  dbusService = "org.telegram.desktop.service";
}
