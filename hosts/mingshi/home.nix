{ ... }:

{
  home.username = "mingshi";
  home.homeDirectory = "/home/mingshi";
  home.stateVersion = "23.11";

  imports = [
    ../../home.nix
    ../../modules/desktop-mime.nix
  ];

  # Initial and fallback defaults; later GUI choices live in a writable user file.
  # These desktop IDs do not install the corresponding applications through Nix.
  xdg.mimeApps = {
    defaultApplications = {
      "application/epub+zip" = [ "ReadAny.desktop" ];
      "x-scheme-handler/codex" = [ "chatgpt.desktop" ];
      "x-scheme-handler/discord-1490863275074781305" = [ "koodo-reader.desktop" ];
      "x-scheme-handler/karing" = [ "karing.desktop" ];
      "x-scheme-handler/koodo-reader" = [ "koodo-reader.desktop" ];
    };
    associations.added = {
      "application/epub+zip" = [ "ReadAny.desktop" ];
      "x-scheme-handler/discord-1490863275074781305" = [ "koodo-reader.desktop" ];
      "x-scheme-handler/karing" = [ "karing.desktop" ];
      "x-scheme-handler/koodo-reader" = [ "koodo-reader.desktop" ];
    };
  };
}
