{ config }:
{
  workingDirectory = "${
    config.xdg.userDirs.download or "${config.home.homeDirectory}/Downloads"
  }/nix";
  dataDirs = "${config.home.homeDirectory}/.nix-profile/share:/nix/var/nix/profiles/default/share:${config.home.homeDirectory}/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share";
}
