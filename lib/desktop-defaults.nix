{ config }:
let
  homeDir = config.home.homeDirectory;
  preferredPathEntries = [
    "${homeDir}/.local/bin"
    "/usr/local/bin"
    "/usr/bin"
    "/usr/local/sbin"
    "/usr/sbin"
    "${homeDir}/.cache/.bun/bin"
  ];
  nixPathEntries = [
    "${homeDir}/.nix-profile/bin"
    "/nix/var/nix/profiles/default/bin"
  ];
in
{
  inherit preferredPathEntries nixPathEntries;
  sessionPath = builtins.concatStringsSep ":" (preferredPathEntries ++ nixPathEntries);
  workingDirectory = "${config.xdg.userDirs.download or "${homeDir}/Downloads"}/nix";
  dataDirs = "${homeDir}/.nix-profile/share:/nix/var/nix/profiles/default/share:${homeDir}/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share";
}
