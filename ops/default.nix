{ pkgs }:
let
  refreshScript = pkgs.writeShellScript "hms-refresh" (
    builtins.replaceStrings
      [
        "@grep_bin@"
        "@awk_bin@"
        "@curl_bin@"
        "@jq_bin@"
        "@nix_bin@"
        "@nix_prefetch_url_bin@"
      ]
      [
        "${pkgs.gnugrep}/bin/grep"
        "${pkgs.gawk}/bin/awk"
        "${pkgs.curl}/bin/curl"
        "${pkgs.jq}/bin/jq"
        "${pkgs.nix}/bin/nix"
        "${pkgs.nix}/bin/nix-prefetch-url"
      ]
      (builtins.readFile ./hms-refresh.sh)
  );
  testRunner = pkgs.writeShellApplication {
    name = "hm-ci-tests";
    runtimeInputs = with pkgs; [
      bash
      coreutils
      diffutils
      findutils
      gawk
      git
      gnugrep
      gnused
      jq
      nix
      ripgrep
    ];
    text = ''exec bash tests/ci.sh "$@"'';
  };
in
{
  formatter = pkgs.writeShellScriptBin "nixfmt" ''
    set -euo pipefail
    files=()
    flags=()
    for arg in "$@"; do
      if [[ "$arg" == -* ]]; then
        flags+=("$arg")
      else
        files+=("$arg")
      fi
    done
    if [ "''${#files[@]}" -eq 0 ]; then
      # The index still lists files deleted in the working tree.
      while IFS= read -r -d "" file; do
        if [[ -f "$file" ]]; then files+=("$file"); fi
      done < <(${pkgs.git}/bin/git ls-files -z -- '*.nix' 2>/dev/null || ${pkgs.findutils}/bin/find . -type f -name '*.nix' -print0)
      if [ "''${#files[@]}" -eq 0 ]; then exit 0; fi
    fi
    exec ${pkgs.nixfmt}/bin/nixfmt "''${flags[@]}" "''${files[@]}"
  '';

  apps = {
    test = {
      type = "app";
      meta.description = "Run CI-safe tests from the working tree; --eval-only skips the full home build";
      program = "${testRunner}/bin/hm-ci-tests";
    };
    update = {
      type = "app";
      meta.description = "Refresh NVIDIA driver and Zotero source metadata; does not switch";
      program = "${refreshScript}";
    };
  };
}
