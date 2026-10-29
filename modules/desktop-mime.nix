{
  config,
  lib,
  pkgs,
  ...
}:
let
  defaults = config.xdg.configFile."mimeapps.list".source;
  initialize = pkgs.writeShellApplication {
    name = "hm-initialize-mimeapps";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ../ops/mime-apps-init.sh;
  };
in
{
  options.local.desktop.mimeDefaultsPackage = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Read-only MIME defaults below writable desktop preferences in XDG lookup order.";
  };

  config = {
    # Keep HM's MIME renderer, but never link its read-only output over files
    # that KDE, browsers and Electron applications legitimately need to edit.
    xdg.configFile."mimeapps.list".enable = lib.mkForce false;
    xdg.dataFile."applications/mimeapps.list".enable = lib.mkForce false;

    local.desktop.mimeDefaultsPackage = pkgs.runCommand "hm-mime-defaults" { } ''
      install -Dm444 ${defaults} "$out/share/applications/mimeapps.list"
    '';
    home.packages = [ config.local.desktop.mimeDefaultsPackage ];

    # Removing the old HM-owned links happens first. Seed a regular, writable
    # user file once; future switches must preserve it, including GUI changes.
    # The profile's read-only defaults still supply newly introduced handlers.
    home.activation.initializeMimeApps = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run ${initialize}/bin/hm-initialize-mimeapps ${
        lib.escapeShellArgs [
          defaults
          "${config.xdg.configHome}/mimeapps.list"
        ]
      }
    '';
  };
}
