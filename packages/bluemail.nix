{ pkgs }:
pkgs.bluemail.overrideAttrs (oldAttrs: {
  nativeBuildInputs = (oldAttrs.nativeBuildInputs or [ ]) ++ [
    pkgs.asar
    pkgs.python3
  ];
  postInstall = (oldAttrs.postInstall or "") + ''
    PAPLAY_BIN="${pkgs.pulseaudio}/bin/paplay" \
    python3 ${./bluemail-patch.py} "$out/opt/bluemail/resources/app.asar" "${pkgs.asar}/bin/asar"
  '';
})
