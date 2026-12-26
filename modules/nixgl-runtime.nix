{
  config,
  lib,
  pkgs,
  ...
}:

let
  types = lib.types;
  nvidiaDriverMeta = builtins.fromJSON (builtins.readFile ../nvidia/driver.json);
  nvidiaVersion = nvidiaDriverMeta.version;
  nvidiaHash = nvidiaDriverMeta.hash;
  fcitxEnv = import ./fcitx-env.nix;
  nixglPackages = pkgs.callPackage ../nixgl-noimpure.nix {
    inherit nvidiaVersion nvidiaHash;
    # All wrapped catalog apps are 64-bit x86_64; skip the ~756 MiB i686 driver closure.
    enable32bits = false;
  };
  nixGLPackage = nixglPackages.nixGLNvidia;
  nixGLBin = "${nixGLPackage}/bin/nixGLNvidia-${nvidiaVersion}";
  nixglApps = import ../apps {
    enabledApps = config.local.nixgl.appSelection;
    inherit
      config
      pkgs
      nixGLBin
      fcitxEnv
      ;
  };
in
{
  options.local.nixgl = {
    appSelection = lib.mkOption {
      type = types.nullOr (types.listOf types.str);
      default = null;
      description = "Catalog file IDs to install (without .nix); null keeps all enabled apps.";
      example = [
        "anki"
        "zotero"
      ];
    };
    enabledApps = lib.mkOption {
      type = types.listOf types.str;
      readOnly = true;
    };
    fcitxEnv = lib.mkOption {
      type = types.attrsOf types.str;
      readOnly = true;
    };
    nvidiaVersion = lib.mkOption {
      type = types.str;
      readOnly = true;
    };
    nvidiaHash = lib.mkOption {
      type = types.str;
      readOnly = true;
    };
    package = lib.mkOption {
      type = types.package;
      readOnly = true;
    };
    bin = lib.mkOption {
      type = types.str;
      readOnly = true;
    };
    appPackages = lib.mkOption {
      type = types.listOf types.package;
      readOnly = true;
    };
    compatibilityPolicies = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
    appInventory = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
    electronRepairProfiles = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
    shellAliases = lib.mkOption {
      type = types.attrsOf types.str;
      readOnly = true;
    };
    binScripts = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
    desktopEntries = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
    mimeAssociations = lib.mkOption {
      type = types.attrsOf types.anything;
      readOnly = true;
    };
  };

  config.local.nixgl = {
    enabledApps = nixglApps.enabledApps;
    inherit
      fcitxEnv
      nvidiaVersion
      nvidiaHash
      ;
    package = nixGLPackage;
    bin = nixGLBin;
    appPackages = nixglApps.packages;
    compatibilityPolicies = nixglApps.compatibilityPolicies;
    appInventory = nixglApps.appInventory;
    electronRepairProfiles = nixglApps.electronRepairProfiles;
    shellAliases = nixglApps.shellAliases;
    binScripts = nixglApps.binScripts;
    desktopEntries = nixglApps.desktopEntries;
    mimeAssociations = nixglApps.mimeAssociations;
  };
}
