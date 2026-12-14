{
  pkgs,
  home,
  src,
}:
{
  app-catalog = import ./app-catalog.nix { inherit pkgs; };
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
    bash ${./artifact-locations.sh} ${src}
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
        cp -r ${src} src && cd src
        bash tests/source-refresh.sh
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
      ${zotero}/bin/zotero --version | grep -F '140.'
      grep -Fx 'Version=${zotero.version}' ${zotero}/lib/zotero/app/application.ini
      grep -F 'Milestone=140.' ${zotero}/lib/zotero/platform.ini
      touch "$out"
    '';
  gearlever = home.pkgs.gearlever;
}
