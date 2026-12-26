{ config, pkgs, ... }:

{
  home.packages =
    config.local.nixgl.appPackages
    ++ (with pkgs; [
      onedrivegui
      kdePackages.kate
      # System Nix (/nix/var/nix/profiles/default/bin/nix) is already on PATH;
      # installing pkgs.nix here shadows it in zsh and causes client/daemon
      # version drift. hmgc and hms-refresh.sh reference ${pkgs.nix} directly.
      # nixfmt / nix-du / nix-index / nix-tree were dropped from the permanent
      # profile (~373 MB, referenced by no script). Run them on demand instead:
      #   nix run nixpkgs#nix-tree   nix run nixpkgs#nix-du   nix run nixpkgs#nix-index
      # nixfmt is available via `nix fmt` (flake formatter) and the devShell.
      xdg-utils
      vulkan-tools
      nsc
      mamba-cpp
      micromamba
      pixi
      vivid
      spotify
      config.local.nixgl.package
    ]);
}
