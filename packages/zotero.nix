{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  patchelfUnstable,
  wrapGAppsHook3,
  makeWrapper,
  alsa-lib,
  curl,
  dbus,
  dbus-glib,
  gtk3,
  libGL,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxt,
  libxtst,
  libva,
  pciutils,
  pulseaudio,
  speechd-minimal,
  stdenv,
}:

let
  source = import ../sources/zotero.nix { inherit fetchurl; };
in
stdenvNoCC.mkDerivation {
  pname = "zotero-bin";
  inherit (source) version src;

  nativeBuildInputs = [
    autoPatchelfHook
    patchelfUnstable
    wrapGAppsHook3
    makeWrapper
  ];
  buildInputs = [
    alsa-lib
    dbus
    dbus-glib
    gtk3
    libGL
    libx11
    libxcb
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxt
    libxtst
    stdenv.cc.cc.lib
  ];
  # Gecko loads these with dlopen, so autoPatchelf cannot discover them itself.
  runtimeDependencies = map lib.getLib [
    curl
    libGL
    libva
    pciutils
    pulseaudio
    speechd-minimal
  ];

  dontBuild = true;
  dontStrip = true;
  # Preserve Gecko's relrhack relocation offsets (same as nixpkgs firefox-bin).
  patchelfFlags = [ "--no-clobber-old-sections" ];
  postPatch = ''
    # Upstream forces Wayland. Allow the app catalog to select XWayland while
    # retaining upstream's default for users launching this package directly.
    substituteInPlace zotero \
      --replace-fail 'export MOZ_ENABLE_WAYLAND=1' 'export MOZ_ENABLE_WAYLAND="''${MOZ_ENABLE_WAYLAND:-1}"'
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/zotero" "$out/bin"
    cp -r . "$out/lib/zotero/"
    # Updates belong to the fixed Nix source pin, not an in-app store mutation.
    rm -f "$out/lib/zotero/updater"
    makeWrapper "$out/lib/zotero/zotero" "$out/bin/zotero"
    for size in 32 64 128; do
      install -Dm444 "icons/icon$size.png" \
        "$out/share/icons/hicolor/''${size}x''${size}/apps/zotero.png"
    done
    runHook postInstall
  '';

  meta = {
    description = "Collect, organize, cite, and share research sources (official runtime)";
    homepage = "https://www.zotero.org";
    license = lib.licenses.agpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "zotero";
  };
}
