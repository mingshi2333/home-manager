# Auto-discover and aggregate nixGL-wrapped application declarations.
#
# Every .nix file in this directory (except default.nix) declares one
# application. To add a new app, create a new file — no other file needs
# to be modified.
{
  config,
  pkgs,
  nixGLBin,
  fcitxEnv,
  enabledApps ? null,
  ...
}:

let
  engine = import ../lib/nixgl-wrapper.nix {
    inherit
      config
      pkgs
      nixGLBin
      fcitxEnv
      ;
  };

  appArgs = {
    inherit config pkgs;
    inherit (engine)
      standardApp
      customApp
      electronProfiledApp
      ;
  };

  # Auto-discover: every .nix in this directory except default.nix is an app.
  dirEntries = builtins.readDir ./.;
  isAppFile =
    name: type: type == "regular" && name != "default.nix" && builtins.match ".*\\.nix" name != null;
  appFileNames = builtins.filter (name: isAppFile name dirEntries.${name}) (
    builtins.attrNames dirEntries
  );
  catalogIdFromFile = name: builtins.replaceStrings [ ".nix" ] [ "" ] name;
  apps = builtins.listToAttrs (
    map (f: {
      name = catalogIdFromFile f;
      value = import (./. + "/${f}") appArgs;
    }) appFileNames
  );

in
engine.buildCatalog { inherit apps enabledApps; }
