{ pkgs, home }:
let
  cfg = home.config;
  defaults = cfg.local.desktop.mimeDefaultsPackage;
in
assert cfg.xdg.mimeApps.enable;
assert !(cfg.xdg.configFile."mimeapps.list".enable);
assert !(cfg.xdg.dataFile."applications/mimeapps.list".enable);
assert builtins.elem "linkGeneration" cfg.home.activation.initializeMimeApps.after;
assert pkgs.lib.hasPrefix "run " cfg.home.activation.initializeMimeApps.data;
pkgs.runCommand "check-hmu-regressions"
  {
    nativeBuildInputs = with pkgs; [
      coreutils
      diffutils
      findutils
      gnugrep
      xdg-utils
    ];
  }
  ''
    # Build and execute the actual host nixGL wrapper. Evaluating only the full
    # home drvPath would miss build-time validation dependency regressions.
    ${cfg.local.nixgl.bin} ${pkgs.coreutils}/bin/true
    bash ${./mime-apps-init.sh} ${../ops/mime-apps-init.sh}

    export XDG_CONFIG_HOME="$TMPDIR/user/config"
    export XDG_CONFIG_DIRS="$TMPDIR/system-config"
    export XDG_DATA_HOME="$TMPDIR/user/data"
    export XDG_DATA_DIRS="${defaults}/share"
    export XDG_CURRENT_DESKTOP=X-Generic
    unset KDE_SESSION_VERSION DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
    mkdir -p "$XDG_CONFIG_HOME" "$XDG_CONFIG_DIRS" "$XDG_DATA_HOME/applications"

    # Isolate lookup from the real desktop; the real generated MIME defaults
    # must be found even for a new handler absent from the writable user file.
    for app in chromium-browser user-pdf; do
      cat > "$XDG_DATA_HOME/applications/$app.desktop" <<EOF
    [Desktop Entry]
    Type=Application
    Name=$app
    Exec=${pkgs.coreutils}/bin/true
    MimeType=application/pdf;
    EOF
    done
    test "$(xdg-mime query default application/pdf)" = chromium-browser.desktop

    # The desktop can change its preference without changing the HM fallback.
    baseline_hash=$(sha256sum "${defaults}/share/applications/mimeapps.list")
    xdg-mime default user-pdf.desktop application/pdf
    test -f "$XDG_CONFIG_HOME/mimeapps.list"
    test ! -L "$XDG_CONFIG_HOME/mimeapps.list"
    test "$(xdg-mime query default application/pdf)" = user-pdf.desktop
    bash ${../ops/mime-apps-init.sh} \
      "${defaults}/share/applications/mimeapps.list" "$XDG_CONFIG_HOME/mimeapps.list"
    test "$(xdg-mime query default application/pdf)" = user-pdf.desktop
    test "$(sha256sum "${defaults}/share/applications/mimeapps.list")" = "$baseline_hash"
    touch "$out"
  ''
