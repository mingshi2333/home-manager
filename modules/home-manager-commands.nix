{
  config,
  lib,
  pkgs,
  ...
}:

let
  repository = config.local.hm.repository;
  desktopDefaults = import ../lib/desktop-defaults.nix { inherit config; };
  zshPreferredPath =
    lib.concatMapStringsSep " " lib.escapeShellArg
      desktopDefaults.preferredPathEntries;
  zshRemoveNixPathLines = lib.concatMapStringsSep "\n" (
    p: "path=(\${path:#${lib.escapeShellArg p}})"
  ) desktopDefaults.nixPathEntries;
  zshAppendNixPath = lib.concatMapStringsSep " " lib.escapeShellArg desktopDefaults.nixPathEntries;
  mkCommand = text: {
    text = ''
      #!${pkgs.runtimeShell}
      set -euo pipefail
      cd ${lib.escapeShellArg repository}
    ''
    + text;
    executable = true;
  };
  commandScripts = {
    ".local/bin/hms" = mkCommand ''
      # Applying local edits is reproducible: never update inputs or source pins.
      exec nix run .#home-manager -- switch --flake . "$@"
    '';
    ".local/bin/hmu" = mkCommand ''
      # An update cannot be a switch-only dry run. Do not silently ignore
      # arguments and mutate inputs when the caller intended a preview.
      if [ "$#" -ne 0 ]; then
        echo 'hmu takes no arguments and updates versions. Use hms -n to preview local changes.' >&2
        exit 2
      fi
      export NIX_SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
      export SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
      nix flake update
      nix run .#update
      nix run .#home-manager -- switch --flake . || {
        status=$?
        echo '[hmu] Home Manager switch failed after updating inputs. Use hms -n to retry with the same lock file.' >&2
        exit "$status"
      }
    '';
    ".local/bin/hmr" = mkCommand ''
      exec nix run .#home-manager -- switch --rollback --flake . "$@"
    '';
    ".local/bin/hmb" = mkCommand (
      builtins.readFile ../ops/artifact-root.sh
      + ''
        repo_dir=${lib.escapeShellArg repository}
        build_dir="$(hm_artifact_root ${lib.escapeShellArg config.xdg.stateHome})/build/manual"
        mkdir -p "$build_dir"
        if [ -e "$build_dir/result" ] && [ ! -L "$build_dir/result" ]; then
          echo "Refusing to overwrite a user file: $build_dir/result" >&2
          exit 1
        fi
        # Nix replaces this symlink only after a successful build. Keep the
        # previous successful result available when the new build fails.
        cd "$build_dir"
        exec nix run "$repo_dir#home-manager" -- build --flake "$repo_dir" "$@"
      ''
    );
    ".local/bin/hmgc" = mkCommand ''
      exec ${hmGcCmd}
    '';
  };
  gcScript = ''
    set -euo pipefail

    profile_path="${config.xdg.stateHome}/nix/profiles/profile"
    home_manager_path="${config.xdg.stateHome}/nix/profiles/home-manager"

    if [ -e "$profile_path" ]; then
      ${pkgs.nix}/bin/nix-env --profile "$profile_path" --delete-generations old
    fi

    if [ -e "$home_manager_path" ]; then
      ${config.programs.home-manager.package}/bin/home-manager expire-generations "-3 days"
    fi

    ${pkgs.nix}/bin/nix-collect-garbage
    ${pkgs.nix}/bin/nix-store --optimise
  '';
  hmGcCmd = pkgs.writeShellScript "hmgc-cleanup" gcScript;
in
{
  options.local.hm = {
    repository = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.config/home-manager";
      description = "Working-tree repository used by Home Manager helper commands.";
    };
    gcScript = lib.mkOption {
      type = lib.types.lines;
      readOnly = true;
      description = "Generated cleanup script, exposed for checks without building or running GC.";
    };
  };
  config = {
    local.hm.gcScript = gcScript;
    assertions = [
      {
        assertion =
          lib.intersectLists (builtins.attrNames commandScripts) (
            builtins.attrNames config.local.nixgl.binScripts
          ) == [ ];
        message = "Application launchers must not shadow Home Manager helper commands.";
      }
    ];
    home.file =
      config.local.nixgl.binScripts
      // commandScripts
      // {
        ".zshenv".text = ''
          if [[ -o interactive ]] && [[ -x "$HOME/.nix-profile/bin/mamba" ]]; then
            mamba() {
              local _mamba_real="$HOME/.nix-profile/bin/mamba"
              if [[ "''${1-}" == "shell" && "''${2-}" == "hook" ]]; then
                "$_mamba_real" "$@" | sed -E "s#\"[^\"]*/\\.mamba-wrapped\"#\"$_mamba_real\"#g"
              else
                "$_mamba_real" "$@"
              fi
            }
          fi
        '';

        ".zsh_aliases".text =
          let
            escapeAliasValue = v: builtins.replaceStrings [ "'" ] [ "'\\''" ] v;
            allAliases = config.local.nixgl.shellAliases // {
              hms = "~/.local/bin/hms";
              hmu = "~/.local/bin/hmu";
              hmr = "~/.local/bin/hmr";
              hmb = "~/.local/bin/hmb";
              hmgc = "~/.local/bin/hmgc";
            };
          in
          pkgs.lib.concatStringsSep "\n" (
            pkgs.lib.mapAttrsToList (k: v: "alias ${k}='${escapeAliasValue v}'") allAliases
          );

        ".config/home-manager/zsh-extra.sh".text = ''
          if [ -n "$ZSH_VERSION" ]; then
            path=(${zshPreferredPath} ''${path})
          ${zshRemoveNixPathLines}
            path+=(${zshAppendNixPath})
            typeset -U path
            export PATH
          fi
        '';
      };
  };
}
