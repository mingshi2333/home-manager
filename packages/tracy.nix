{ pkgs }:
# Tracy chooses its window backend at build time, not via QT_QPA_PLATFORM.
(pkgs.tracy.override { withWayland = false; }).overrideAttrs (oldAttrs: {
  buildInputs = (oldAttrs.buildInputs or [ ]) ++ [
    pkgs.libx11
    pkgs.libxrandr
    pkgs.libglvnd
  ];
  postBuild = pkgs.lib.replaceStrings [ "ninja -C" ] [ ''ninja -j"$NIX_BUILD_CORES" -C'' ] (
    oldAttrs.postBuild or ""
  );
  postPatch = (oldAttrs.postPatch or "") + ''
    # GCC 16 no longer exposes uint*_t through unrelated standard headers.
    # Keep the fix local and harmless once upstream includes cstdint itself.
    if ! grep -Fq '#include <cstdint>' server/tracy_robin_hood.h; then
      substituteInPlace server/tracy_robin_hood.h \
        --replace-fail '#include <algorithm>' $'#include <algorithm>\n#include <cstdint>'
    fi
  '';
})
