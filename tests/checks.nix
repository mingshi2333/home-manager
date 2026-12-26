{ pkgs, home }:
let
  # Include only each test's fixtures so unrelated edits keep its cache valid.
  testSource =
    files:
    pkgs.lib.fileset.toSource {
      root = ../.;
      fileset = pkgs.lib.fileset.unions files;
    };
  artifactSource = testSource [
    ./artifact-locations.sh
    ./session-validation-lib.sh
    ../ops/artifact-root.sh
  ];
  refreshSource = testSource [
    ./source-refresh.sh
    ../ops/hms-refresh.sh
    ../nvidia/driver.json
    ../sources/zotero.json
  ];
in
{
  app-catalog = import ./app-catalog.nix { inherit pkgs; };
  hmu-regressions = import ./hmu-regressions.nix { inherit pkgs home; };
  rbw-notification-timeout = home.pkgs.rbw;
  # Keep the host's real nixGL derivation covered by upstream compatibility checks.
  nixgl-wrapper = home.config.local.nixgl.package;
  app-selection =
    let
      selected =
        (home.extendModules {
          modules = [
            {
              local.nixgl.appSelection = [
                "anki"
                "zotero"
              ];
            }
          ];
        }).config;
    in
    assert
      selected.local.nixgl.enabledApps == [
        "anki"
        "zotero"
      ];
    assert !(selected.local.nixgl.shellAliases ? wechat);
    assert
      builtins.attrNames selected.local.nixgl.appInventory
      == builtins.attrNames home.config.local.nixgl.appInventory;
    pkgs.runCommand "check-app-selection" { } ''touch "$out"'';
  activation-safety =
    assert !(home.config.home.activation ? resetFailedUserUnits);
    import ./activation-safety.nix {
      inherit pkgs;
      activation = home.config.home.activation.restartPlasma.data;
    };
  bitwarden-autotype-arguments =
    let
      python = pkgs.python3.withPackages (ps: [ ps.configargparse ]);
      rofiConfig = pkgs.writeText "rofi-rbw.rc" home.config.xdg.configFile."rofi-rbw.rc".text;
    in
    pkgs.runCommand "check-bitwarden-autotype-arguments"
      {
        nativeBuildInputs = [ python ];
        PYTHONPATH = "${pkgs.rofi-rbw}/${pkgs.python3.sitePackages}";
      }
      ''
        export HOME="$TMPDIR/home"
        export XDG_CONFIG_HOME="$HOME/.config"
        export XDG_CONFIG_DIRS="$TMPDIR/empty-config"
        export XDG_CACHE_HOME="$HOME/.cache"
        export XDG_DATA_HOME="$HOME/.local/share"
        export DBUS_SESSION_BUS_ADDRESS="unix:path=$TMPDIR/no-session-bus"
        export DRY_RUN_CMD=""
        mkdir -p "$XDG_CONFIG_HOME" "$XDG_CONFIG_DIRS"
        cp ${rofiConfig} "$XDG_CONFIG_HOME/rofi-rbw.rc"
        ${home.config.home.activation.configureRofiRbwShortcut.data}
        python ${./bitwarden-autotype-arguments.py}
        touch "$out"
      '';
  desktop-refresh = pkgs.runCommand "check-desktop-refresh" { } ''
    bash ${./desktop-refresh.sh} ${../ops/desktop-refresh.sh}
    touch "$out"
  '';
  artifact-locations = pkgs.runCommand "check-artifact-locations" { } ''
    bash ${artifactSource}/tests/artifact-locations.sh
    touch "$out"
  '';
  source-refresh =
    pkgs.runCommand "check-source-refresh"
      {
        nativeBuildInputs = with pkgs; [
          jq
          gnugrep
          gawk
          gnused
        ];
      }
      ''
        bash ${refreshSource}/tests/source-refresh.sh
        touch "$out"
      '';
  # Font tests alone never fetch the application. Check the actual pinned
  # binary without building the GUI closure or launching WeChat.
  wechat-source =
    let
      wechat = home.pkgs.wechat;
    in
    pkgs.runCommand "check-wechat-source" { nativeBuildInputs = [ pkgs.dpkg ]; } ''
      test "$(dpkg-deb -f ${wechat.src} Package)" = wechat
      test "$(dpkg-deb -f ${wechat.src} Version)" = ${pkgs.lib.escapeShellArg wechat.version}
      touch "$out"
    '';
  wechat-fonts = import ./wechat-fonts.nix {
    pkgs = home.pkgs;
    fontConfig = home.config.local.nixgl.compatibilityPolicies.wechat.extraEnv.FONTCONFIG_FILE;
  };
  zotero-runtime =
    let
      zotero = pkgs.callPackage ../packages/zotero.nix { };
    in
    pkgs.runCommand "check-zotero-runtime" { } ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      milestone=$(sed -n 's/^Milestone=//p' ${zotero}/lib/zotero/platform.ini)
      test -n "$milestone"
      ${zotero}/bin/zotero --version | grep -F "$milestone"
      grep -Fx 'Version=${zotero.version}' ${zotero}/lib/zotero/app/application.ini
      touch "$out"
    '';
  bluemail-patch =
    pkgs.runCommand "check-bluemail-patch"
      {
        nativeBuildInputs = [
          pkgs.asar
          pkgs.python3
        ];
      }
      ''
        mkdir -p "$TMPDIR/fixture/node_modules/sound-play/build"
        cat > "$TMPDIR/fixture/node_modules/sound-play/build/main.js" <<'EOF'
        module.exports = { play: async () => {} };
        EOF
        cat > "$TMPDIR/fixture/main.js" <<'EOF'
        ipcMain.on('play-email-sound', async (event, payload) => {
        });
        function sendNotification(emailPayload) {
          log.log('[sendNotification] -------------------');
          if (!ToastNotification) {
            log.log('[sendNotification]  no ToastNotification');
            return;
          }
        }
        EOF
        cat > "$TMPDIR/fixture/preload.js" <<'EOF'
        const {contextBridge, ipcRenderer, shell} = require('electron');
        const electronHandler = {
          playEmailSound: (payload) => ipcRenderer.send('play-email-sound',payload),
        };
        EOF
        asar pack "$TMPDIR/fixture" "$TMPDIR/app.asar"
        PAPLAY_BIN="/nix/store/fake-pulseaudio/bin/paplay" \
          python3 ${../packages/bluemail-patch.py} "$TMPDIR/app.asar" "$(command -v asar)"
        asar extract "$TMPDIR/app.asar" "$TMPDIR/out"
        grep -Fq "execFile" "$TMPDIR/out/node_modules/sound-play/build/main.js"
        grep -Fq "/nix/store/fake-pulseaudio/bin/paplay" "$TMPDIR/out/node_modules/sound-play/build/main.js"
        ! grep -Fq "aplay" "$TMPDIR/out/node_modules/sound-play/build/main.js"
        grep -Fq "playNewMailNotificationSound" "$TMPDIR/out/main.js"
        grep -Fq "playNotificationSound" "$TMPDIR/out/preload.js"
        ! grep -Fq "Notification.prototype =" "$TMPDIR/out/preload.js"

        # Verify fail-fast when upstream changes an expected anchor.
        printf 'broken\n' > "$TMPDIR/fixture/main.js"
        asar pack "$TMPDIR/fixture" "$TMPDIR/broken.asar"
        if python3 ${../packages/bluemail-patch.py} "$TMPDIR/broken.asar" "$(command -v asar)" 2>"$TMPDIR/err"; then
          echo "expected bluemail-patch.py to fail on missing anchor" >&2
          exit 1
        fi
        grep -Fq "expected anchor not found" "$TMPDIR/err"
        touch "$out"
      '';
  gearlever = home.pkgs.gearlever;
}
