{ config, pkgs, ... }:

let
  hmRollbackCmd = "nix run .#home-manager -- switch --rollback --flake .";
  commandScripts = {
    ".local/bin/hmu" = {
      text = ''
        #!${pkgs.runtimeShell}
        set -euo pipefail
        cd ~/.config/home-manager
        export NIX_SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
        export SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem
        nix flake update
        nix run .#update
        exec nix run .#home-manager -- switch --flake .
      '';
      executable = true;
    };
    ".local/bin/hmr" = {
      text = ''
        #!${pkgs.runtimeShell}
        set -euo pipefail
        cd ~/.config/home-manager
        exec ${pkgs.runtimeShell} -lc '${hmRollbackCmd}'
      '';
      executable = true;
    };
    ".local/bin/hmb" = {
      text = ''
        #!${pkgs.runtimeShell}
        set -euo pipefail
        repo_dir="$HOME/.config/home-manager"
        desktop_dir=""

        if command -v xdg-user-dir >/dev/null 2>&1; then
          desktop_dir="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
        fi

        if [ -z "$desktop_dir" ] || [ "$desktop_dir" = "$HOME" ]; then
          desktop_dir="$HOME/Desktop"
        fi

        build_dir="$desktop_dir/home-manager/build/manual"
        mkdir -p "$build_dir"
        rm -f "$build_dir/result"
        cd "$build_dir"
        exec nix run "$repo_dir#home-manager" -- build --flake "$repo_dir"
      '';
      executable = true;
    };
    ".local/bin/hmgc" = {
      text = ''
        #!${pkgs.runtimeShell}
        set -euo pipefail
        cd ~/.config/home-manager
        exec ${hmGcCmd}
      '';
      executable = true;
    };
  };
  hmGcCmd = pkgs.writeShellScript "hmgc-cleanup" ''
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
in
{
  # KDE launches every app as a transient `app-*@<uuid>.service`; a crash
  # leaves that unit "failed" until reset, which degrades the user session and
  # makes every home-manager switch print its degraded-session warning table.
  # Clear stale remnants just before the systemd reload step so the warning
  # only surfaces problems that are still live. Journal evidence is untouched;
  # genuinely recurring failures (unlike one-off crashes) re-fail on next boot
  # and stay visible via `systemctl --user --failed`.
  home.activation.resetFailedUserUnits = config.lib.dag.entryBefore [ "reloadSystemd" ] ''
    if command -v systemctl >/dev/null 2>&1; then
      $DRY_RUN_CMD systemctl --user reset-failed 2>/dev/null || true
    fi
  '';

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
          path=(''${HOME}/.local/bin /usr/local/bin /usr/bin /usr/local/sbin /usr/sbin ''${HOME}/.cache/.bun/bin ''${path})
          path=(''${path:#''${HOME}/.nix-profile/bin} ''${path:#/nix/var/nix/profiles/default/bin})
          path+=("''${HOME}/.nix-profile/bin" /nix/var/nix/profiles/default/bin)
          typeset -U path
          export PATH
        fi
      '';
    };
}
