{
  config,
  pkgs,
  standardApp,
  ...
}:
let
  # WeChat runs inside an FHS environment that replaces the host /usr. Keep
  # its fallback fonts and configuration on /nix/store paths, which remain
  # visible inside that sandbox, while retaining per-user XDG fonts.
  wechatFontConfig = pkgs.writeText "wechat-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <cachedir prefix="xdg">fontconfig</cachedir>
      <dir prefix="xdg">fonts</dir>
      <dir>${pkgs.noto-fonts}/share/fonts</dir>
      <dir>${pkgs.noto-fonts-cjk-sans}/share/fonts</dir>
      <dir>${pkgs.noto-fonts-color-emoji}/share/fonts</dir>
      <include ignore_missing="yes">${pkgs.fontconfig.out}/etc/fonts/conf.d</include>
      <alias binding="strong">
        <family>sans-serif</family>
        <prefer>
          <family>Noto Sans</family>
          <family>Noto Sans CJK SC</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>
      <alias binding="strong">
        <family>serif</family>
        <prefer>
          <family>Noto Sans</family>
          <family>Noto Sans CJK SC</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>
      <alias binding="strong">
        <family>monospace</family>
        <prefer>
          <family>Noto Sans Mono</family>
          <family>Noto Sans Mono CJK SC</family>
          <family>Noto Color Emoji</family>
        </prefer>
      </alias>
    </fontconfig>
  '';
in
standardApp {
  pkg = pkgs.wechat;
  platform = "x11";
  extraEnv = {
    FONTCONFIG_FILE = "${wechatFontConfig}";
  };
  compatibility = {
    health = "suspected";
    notes = [
      "Pinned to XCB because the upstream Linux client does not support native Wayland. Its FHS sandbox receives Nix-store-backed Noto Sans, Simplified Chinese CJK, and Color Emoji fallbacks."
    ];
  };
  desktopName = "wechat (nixGL)";
  comment = "wechat Instant Messaging (nixGL)";
  categories = [
    "Network"
    "InstantMessaging"
  ];
  icon = "wechat";
}
