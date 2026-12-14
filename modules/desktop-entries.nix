{
  config,
  lib,
  pkgs,
  ...
}:

let
  desktopDefaults = import ../lib/desktop-defaults.nix { inherit config; };
  mkDesktopItemPackage = import ../lib/desktop-item.nix { inherit pkgs; };
  refreshDesktop = pkgs.writeShellApplication {
    name = "hm-desktop-refresh";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.desktop-file-utils
    ];
    text = builtins.readFile ../ops/desktop-refresh.sh;
  };
in

{
  xdg.enable = true;

  xdg.mimeApps = {
    enable = true;
    defaultApplications = config.local.nixgl.mimeAssociations // {
      "x-scheme-handler/http" = [ "chromium-browser.desktop" ];
      "x-scheme-handler/https" = [ "chromium-browser.desktop" ];
      "application/pdf" = [ "chromium-browser.desktop" ];
    };
  };

  home.packages = map lib.hiPrio (
    lib.mapAttrsToList mkDesktopItemPackage config.local.nixgl.desktopEntries
  );

  # Fedora's system-wide SELinux Troubleshooter autostart
  # (/etc/xdg/autostart/sealertauto.desktop) exits 1 on every login because
  # SELinux is disabled on this host, leaving a failed unit that degrades the
  # user systemd session on every boot. Hidden=true overrides it user-side.
  xdg.configFile."autostart/sealertauto.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=SELinux Troubleshooter
    Hidden=true
  '';

  home.activation.refreshDesktopDatabase = config.lib.dag.entryAfter [ "reloadSystemd" ] ''
    run ${refreshDesktop}/bin/hm-desktop-refresh ${
      lib.escapeShellArgs [
        config.home.homeDirectory
        desktopDefaults.workingDirectory
        desktopDefaults.dataDirs
      ]
    }
  '';
}
