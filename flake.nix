{
  description = "Personal home-manager configuration with modular structure";

  inputs = {
    # nixpkgs follows nixpkgs-unstable: the channel for standalone (non-NixOS)
    # nix users; advances faster than nixos-unstable (no NixOS test gate).
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # Home Manager for declarative user environment management
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Note: nixGL is vendored locally (nixgl-noimpure.nix) so the upstream
    # flake input is intentionally NOT declared here.

    claude-desktop-debian = {
      # Pinned: the local patches in patches/claude-desktop-*.patch target this
      # exact upstream revision. Leaving it floating lets `hms-update` bump it to
      # a tree where the patches no longer apply and the build breaks. Bump this
      # rev deliberately together with refreshing the patches.
      url = "github:aaddrick/claude-desktop-debian/2d1d0c59ffb94c0de8a0c5627d03c28099599792";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      # System architecture
      system = "x86_64-linux";

      # Username - can be overridden if needed
      username = "mingshi";

      pkgs = import nixpkgs {
        inherit system;
        # Unfree packages (claude-desktop, spotify, wpsoffice-cn, karing) are
        # gated by home.nix's `nixpkgs.config.allowUnfree = true`, which is what
        # home-manager actually applies. A predicate on THIS pkgs set would be
        # dead: home-manager re-imports nixpkgs with the module's nixpkgs.config
        # and only takes pkgs.path/overlays/system from here.
        overlays = [
          (_final: prev: {
            # DwarFS 0.14.0's vendored Folly/fbthrift relies on headers that
            # fmt 12.2 no longer includes transitively. Keep only DwarFS on the
            # last known-good fmt release while the rest of nixpkgs stays current.
            dwarfs = prev.dwarfs.override {
              fmt = prev.fmt_12.overrideAttrs (_oldAttrs: {
                version = "12.1.0";
                src = prev.fetchFromGitHub {
                  owner = "fmtlib";
                  repo = "fmt";
                  rev = "12.1.0";
                  hash = "sha256-ZmI1Dv0ZabPlxa02OpERI47jp7zFfjpeWCy1WyuPYZ0=";
                };
                patches = [ ];
              });
            };
          })
        ];
      };

      # Shared source-pin refresher: regenerates `sources/karing.nix` (newest
      # GitHub release incl. pre-releases) and `nvidia/*` (from the host
      # /proc driver version). Exposed below as `nix run .#update` so it always
      # evaluates from the working tree — no frozen store copy, no bootstrap
      # trap — and stays decoupled from activation (it never switches).
      refreshScript = pkgs.writeShellScript "hms-refresh" (
        builtins.replaceStrings
          [
            "@grep_bin@"
            "@awk_bin@"
            "@curl_bin@"
            "@jq_bin@"
            "@nix_bin@"
            "@nix_instantiate_bin@"
            "@nix_prefetch_url_bin@"
          ]
          [
            "${pkgs.gnugrep}/bin/grep"
            "${pkgs.gawk}/bin/awk"
            "${pkgs.curl}/bin/curl"
            "${pkgs.jq}/bin/jq"
            "${pkgs.nix}/bin/nix"
            "${pkgs.nix}/bin/nix-instantiate"
            "${pkgs.nix}/bin/nix-prefetch-url"
          ]
          (builtins.readFile ./ops/hms-refresh.sh)
      );
    in
    {
      packages.${system}.home-manager = home-manager.packages.${system}.home-manager;

      # Home Manager Configuration
      homeConfigurations."${username}" = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;

        # Extra arguments passed to all modules
        extraSpecialArgs = {
          inherit username;
          claudeDesktopDebian = inputs.claude-desktop-debian;
        };

        modules = [
          # Host-specific entry point
          ./hosts/mingshi/home.nix
        ];
      };

      # `nix fmt` and the CI format gate.
      formatter.${system} = pkgs.nixfmt;

      # `nix flake check` evaluates every output (incl. the full home config, so
      # eval errors surface) and builds these checks. Only the two pure
      # ripgrep-based boundary tests are sandbox-safe; the eval/build tests run
      # via `nix run .#test` (tests/ci.sh) and the live-desktop tests stay manual.
      checks.${system} = {
        # Gearlever depends on DwarFS. Build DwarFS directly so dependency
        # compatibility failures surface before the full Home Manager closure.
        dwarfs-fmt-compat = pkgs.dwarfs;
        source-boundaries =
          pkgs.runCommand "check-source-boundaries" { nativeBuildInputs = [ pkgs.ripgrep ]; }
            ''
              cp -r ${self} src && cd src
              bash tests/source-boundaries.sh
              touch $out
            '';
        karing-boundary =
          pkgs.runCommand "check-karing-boundary" { nativeBuildInputs = [ pkgs.ripgrep ]; }
            ''
              cp -r ${self} src && cd src
              bash tests/karing-package-boundary.sh
              touch $out
            '';
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          pkgs.nixfmt
          pkgs.shellcheck
          pkgs.ripgrep
          pkgs.jq
        ];
      };

      apps.${system} = {
        # `nix run .#test` — the CI-safe eval/build test tiers (not the live ones).
        test = {
          type = "app";
          meta.description = "Run the CI-safe test tiers (tests/ci.sh) from the working tree";
          program = "${pkgs.writeShellScript "hm-ci-tests" ''
            exec ${pkgs.bash}/bin/bash tests/ci.sh
          ''}";
        };

        # `nix run .#update` — refresh source pins (karing, nvidia) from the
        # working tree. Refresh only; it never switches. Run a switch afterward
        # (hmu composes both) to apply. Must be invoked from the repo root.
        update = {
          type = "app";
          meta.description = "Refresh managed source pins (karing, nvidia); does not switch";
          program = "${refreshScript}";
        };
      };
    };
}
