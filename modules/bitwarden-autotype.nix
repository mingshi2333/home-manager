{
  config,
  pkgs,
  ...
}:

let
  rofiRbwConfig = ''
    selector=fuzzel
    clipboarder=wl-copy
    typer=ydotool
    typing-start-delay=1
    typing-key-delay=20
    clear-after=20
  '';

  rofiRbwXwaylandCommand = "rofi-rbw --typer xdotool --selector fuzzel --clipboarder wl-copy --typing-start-delay 1 --typing-key-delay 10";

  rofiRbwMenu = pkgs.writeShellScript "rofi-rbw-menu" ''
    set -euo pipefail

    export PATH="${
      pkgs.lib.makeBinPath [
        pkgs.fuzzel
        pkgs.rbw
        pkgs.rofi-rbw
        pkgs.wl-clipboard
        pkgs.xdotool
        pkgs.ydotool
      ]
    }:$PATH"

    choice=$(
      printf '%s\n' \
        "Login - username/password" \
        "Login + TOTP - same page" \
        "Copy TOTP - paste yourself" \
        "Type TOTP - current field" \
        "X11 Login - fallback" |
        fuzzel --dmenu -p "Bitwarden"
    )

    case "$choice" in
      "Login - username/password")
        exec rofi-rbw
        ;;
      "Login + TOTP - same page")
        exec rofi-rbw --target username --target tab --target password --target tab --target totp
        ;;
      "Copy TOTP - paste yourself")
        exec rofi-rbw --action copy --target totp
        ;;
      "Type TOTP - current field")
        exec rofi-rbw --target totp
        ;;
      "X11 Login - fallback")
        exec ${rofiRbwXwaylandCommand}
        ;;
    esac
  '';

  rofiRbwDesktopEntry = ''
    [Desktop Entry]
    Type=Application
    Version=1.5
    Name=Bitwarden Auto-Type Menu
    GenericName=Bitwarden Auto-Type Menu
    Comment=Choose a Bitwarden auto-type action
    Exec=${config.home.homeDirectory}/.local/bin/rofi-rbw-menu
    Terminal=false
    Categories=Utility;Security;
    NoDisplay=true
    Keywords=Bitwarden;rbw;Password;Auto-Type;
    X-KDE-Shortcuts=Ctrl+Alt+B
  '';

  rofiRbwXwaylandDesktopEntry = ''
    [Desktop Entry]
    Type=Application
    Version=1.5
    Name=Bitwarden Auto-Type XWayland
    GenericName=Bitwarden Auto-Type XWayland
    Comment=Open rofi-rbw for XWayland/X11 auto-type
    Exec=${rofiRbwXwaylandCommand}
    Terminal=false
    Categories=Utility;Security;
    NoDisplay=true
    Keywords=Bitwarden;rbw;Password;Auto-Type;XWayland;X11;
    X-KDE-Shortcuts=Ctrl+Alt+Shift+B
  '';

  rofiRbwTotpDesktopEntry = ''
    [Desktop Entry]
    Type=Application
    Version=1.5
    Name=Bitwarden Auto-Type Same-Page TOTP
    GenericName=Bitwarden Auto-Type Same-Page TOTP
    Comment=Open rofi-rbw for username, password, and same-page TOTP auto-type
    Exec=rofi-rbw --target username --target tab --target password --target tab --target totp
    Terminal=false
    Categories=Utility;Security;
    NoDisplay=true
    Keywords=Bitwarden;rbw;Password;Auto-Type;TOTP;
    X-KDE-Shortcuts=Ctrl+Alt+O
  '';

  rofiRbwDesktopFile = pkgs.writeText "rofi-rbw-autotype.desktop" rofiRbwDesktopEntry;
  rofiRbwXwaylandDesktopFile = pkgs.writeText "rofi-rbw-autotype-xwayland.desktop" rofiRbwXwaylandDesktopEntry;
  rofiRbwTotpDesktopFile = pkgs.writeText "rofi-rbw-autotype-totp.desktop" rofiRbwTotpDesktopEntry;
  shortcutDependencies = [
    "installPackages"
    "linkGeneration"
  ];
in

{
  home.packages = with pkgs; [
    rbw
    rofi-rbw
    fuzzel
    wl-clipboard
    xdotool
    ydotool
    pinentry-qt
  ];

  # KWin caches the desktop Exec command across Home Manager generations.
  home.file.".local/bin/rofi-rbw-menu".source = rofiRbwMenu;

  xdg.configFile."rofi-rbw.rc".text = rofiRbwConfig;
  # rbw/config.json holds the account email and self-hosted server URL, so it
  # is kept OUT of the repo (and the Nix store) to avoid publishing them.
  # Maintain the real config at ~/.secrets/rbw-config.json; this symlinks to it
  # out-of-store, leaving the file writable so `rbw config set` keeps working.
  xdg.configFile."rbw/config.json" = {
    source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.secrets/rbw-config.json";
    force = true;
  };

  systemd.user.services.ydotool = {
    Unit = {
      Description = "ydotoold input automation daemon";
      Documentation = [ "man:ydotoold(8)" ];
    };

    Service = {
      Type = "simple";
      ExecStart = "${pkgs.ydotool}/bin/ydotoold";
      ExecReload = "${pkgs.util-linux}/bin/kill -HUP $MAINPID";
      Restart = "always";
      KillMode = "process";
      TimeoutSec = 180;
    };

    Install.WantedBy = [ "default.target" ];
  };

  home.activation.configureRofiRbwShortcut = config.lib.dag.entryAfter shortcutDependencies ''
    # Activation strips the session PATH. Use Fedora's KDE tools to match KWin.
    rofiRbwSavedPath=$PATH
    export PATH="$PATH:/usr/bin"

    $DRY_RUN_CMD mkdir -p "$HOME/.local/share/applications"
    rofiRbwChanged=0
    installRofiRbwDesktop() {
      local src=$1
      local dst="$HOME/.local/share/applications/$2"
      if [ -f "$dst" ] && [ ! -L "$dst" ] && ${pkgs.diffutils}/bin/cmp -s "$src" "$dst"; then
        return 0
      fi
      rofiRbwChanged=1
      $DRY_RUN_CMD rm -f "$dst"
      $DRY_RUN_CMD install -m 0644 "$src" "$dst"
    }
    installRofiRbwDesktop "${rofiRbwDesktopFile}" "rofi-rbw-autotype.desktop"
    installRofiRbwDesktop "${rofiRbwXwaylandDesktopFile}" "rofi-rbw-autotype-xwayland.desktop"
    installRofiRbwDesktop "${rofiRbwTotpDesktopFile}" "rofi-rbw-autotype-totp.desktop"

    if [ -z "''${DRY_RUN_CMD:-}" ]; then
      rofiRbwNeedsRegistration=$rofiRbwChanged
      if [ "$rofiRbwNeedsRegistration" -eq 0 ] && command -v busctl >/dev/null 2>&1 &&
        busctl --user --auto-start=no introspect org.kde.kglobalaccel /kglobalaccel >/dev/null 2>&1; then
        for component in \
          rofi_rbw_autotype_desktop \
          rofi_rbw_autotype_xwayland_desktop \
          rofi_rbw_autotype_totp_desktop; do
          if ! busctl --user introspect org.kde.kglobalaccel "/component/$component" >/dev/null 2>&1; then
            rofiRbwNeedsRegistration=1
            break
          fi
        done
      fi

      if [ "$rofiRbwChanged" -eq 1 ] && command -v kbuildsycoca6 >/dev/null 2>&1; then
        kbuildsycoca6 --noincremental >/dev/null
      fi

      if [ "$rofiRbwNeedsRegistration" -eq 1 ] && command -v busctl >/dev/null 2>&1 &&
        busctl --user --auto-start=no introspect org.kde.kglobalaccel /kglobalaccel >/dev/null 2>&1; then
        # KGlobalAccel may live inside KWin. Drop only our cached desktop
        # components so registration loads their current Exec commands.
        for component in \
          rofi_rbw_autotype_desktop \
          rofi_rbw_autotype_xwayland_desktop \
          rofi_rbw_autotype_totp_desktop; do
          if busctl --user introspect org.kde.kglobalaccel "/component/$component" >/dev/null 2>&1; then
            busctl --user call \
              org.kde.kglobalaccel \
              "/component/$component" \
              org.kde.kglobalaccel.Component \
              cleanUp >/dev/null
          fi
        done

        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          doRegister \
          as \
          4 \
          rofi-rbw-autotype.desktop \
          _launch \
          "Bitwarden Auto-Type" \
          "Bitwarden Auto-Type" >/dev/null

        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          doRegister \
          as \
          4 \
          rofi-rbw-autotype-xwayland.desktop \
          _launch \
          "Bitwarden Auto-Type XWayland" \
          "Bitwarden Auto-Type XWayland" >/dev/null

        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          doRegister \
          as \
          4 \
          rofi-rbw-autotype-totp.desktop \
          _launch \
          "Bitwarden Auto-Type Same-Page TOTP" \
          "Bitwarden Auto-Type Same-Page TOTP" >/dev/null

        # Qt keycodes: Ctrl (0x04000000) | Alt (0x08000000) | Shift (0x02000000) | Key
        # 201326658 = Ctrl+Alt+B, 234881090 = Ctrl+Alt+Shift+B, 201326671 = Ctrl+Alt+O
        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          setShortcut \
          asaiu \
          4 \
          rofi-rbw-autotype.desktop \
          _launch \
          "Bitwarden Auto-Type" \
          "Bitwarden Auto-Type" \
          1 \
          201326658 \
          0 >/dev/null

        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          setShortcut \
          asaiu \
          4 \
          rofi-rbw-autotype-xwayland.desktop \
          _launch \
          "Bitwarden Auto-Type XWayland" \
          "Bitwarden Auto-Type XWayland" \
          1 \
          234881090 \
          0 >/dev/null

        busctl --user call \
          org.kde.kglobalaccel \
          /kglobalaccel \
          org.kde.KGlobalAccel \
          setShortcut \
          asaiu \
          4 \
          rofi-rbw-autotype-totp.desktop \
          _launch \
          "Bitwarden Auto-Type Same-Page TOTP" \
          "Bitwarden Auto-Type Same-Page TOTP" \
          1 \
          201326671 \
          4 >/dev/null
      fi
    fi

    unset -f installRofiRbwDesktop
    unset rofiRbwChanged rofiRbwNeedsRegistration

    export PATH="$rofiRbwSavedPath"
    unset rofiRbwSavedPath
  '';
}
