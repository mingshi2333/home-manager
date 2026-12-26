# Temporary, narrowly scoped upstream compatibility repairs. Keep security
# checks enabled and remove each override once the locked upstream recipe works.
_final: prev: {
  # A stalled notification connection must not hold the vault state lock forever.
  rbw = prev.rbw.overrideAttrs (oldAttrs: {
    patches = (oldAttrs.patches or [ ]) ++ [ ../packages/rbw-notification-timeout.patch ];
  });

  # The 2026-11-20 archive redirects to 4.1.13.26. Some Tencent CDN edges
  # omit the COS headers nixpkgs checks before trying the official URL.
  # Keep nixpkgs' hash and return to its fetcher on the next release.
  wechat =
    if prev.stdenv.hostPlatform.system == "x86_64-linux" && prev.wechat.version == "4.1.13.29" then
      prev.wechat.overrideAttrs (old: {
        src = prev.fetchurl {
          inherit (old.passthru.source.upstream) url;
          inherit (old.passthru.source.src) hash;
        };
      })
    else
      prev.wechat;

  # Upstream sets pname = "onedrivegui" while pyproject.toml names the project
  # "onedrive-gui" (onedrive_gui-*.dist-info), failing pythonMetadataCheckPhase.
  onedrivegui =
    if prev.onedrivegui.pname == "onedrivegui" then
      prev.onedrivegui.overrideAttrs {
        dontCheckPythonMetadata = true;
      }
    else
      prev.onedrivegui;

  # Upstream python3Packages.orjson is now a shim depending on meteorjson, which
  # anki's offline uvWheels cache omits from its explicit pythonDeps list.
  anki =
    let
      pyPkgs = prev.anki.passthru.python.pkgs;
      orjsonDeps = (pyPkgs.orjson.dependencies or [ ]) ++ (pyPkgs.orjson.propagatedBuildInputs or [ ]);
      meteorjson = pyPkgs.meteorjson or null;
    in
    if meteorjson != null && prev.lib.elem meteorjson orjsonDeps then
      prev.anki.overrideAttrs (oldAttrs: {
        env =
          (oldAttrs.env or { })
          // prev.lib.optionalAttrs (oldAttrs ? env && oldAttrs.env ? UV_FIND_LINKS) {
            UV_FIND_LINKS = toString (
              prev.runCommand "anki-uv-wheels-compat" { } ''
                mkdir -p "$out"
                ln -s ${oldAttrs.env.UV_FIND_LINKS}/*.whl "$out"/
                ln -sf ${meteorjson.dist}/*.whl "$out"/
              ''
            );
          };
      })
    else
      prev.anki;
}
