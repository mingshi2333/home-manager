# Project only public configuration; never read rbw credentials or home files.
{ config, lib }:
{
  nixgl = {
    inherit (config.local.nixgl)
      enabledApps
      appInventory
      compatibilityPolicies
      fcitxEnv
      electronRepairProfiles
      desktopEntries
      ;
  };
  home = {
    repositoryArg = lib.escapeShellArg config.local.hm.repository;
    packages = map toString config.home.packages;
    inherit (config.home) sessionVariables;
    scripts = builtins.mapAttrs (_: path: config.home.file.${path}.text) {
      aliases = ".zsh_aliases";
      hms = ".local/bin/hms";
      hmu = ".local/bin/hmu";
      hmr = ".local/bin/hmr";
      hmb = ".local/bin/hmb";
      hmgc = ".local/bin/hmgc";
    };
  };
  desktop = {
    downloadDirectory = config.xdg.userDirs.download;
  };
  bitwarden = {
    rofiConfig = config.xdg.configFile."rofi-rbw.rc".text;
    rbwConfigForce = config.xdg.configFile."rbw/config.json".force;
    ydotoolExec = config.systemd.user.services.ydotool.Service.ExecStart;
    shortcutActivation = config.home.activation.configureRofiRbwShortcut.data;
  };
  maintenance.gcScript = config.local.hm.gcScript;
}
