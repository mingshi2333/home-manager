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
        # Unfree packages (bluemail, spotify, wpsoffice-cn, karing) are
        # gated by home.nix's `nixpkgs.config.allowUnfree = true`, which is what
        # home-manager actually applies. A predicate on THIS pkgs set would be
        # dead: home-manager re-imports nixpkgs with the module's nixpkgs.config
        # and only takes pkgs.path/overlays/system from here.
        overlays = [
          (_final: prev: {
            # Keep Koodo off EOL Electron 41 without disabling security checks.
            # Backport the Electron 42 V8 API fixes for both native dependencies:
            # https://github.com/WiseLibs/better-sqlite3/pull/1475
            # https://github.com/nodejs/nan/pull/1015 (used by cpu-features).
            koodo-reader =
              (prev.koodo-reader.override { electron_41 = prev.electron_42; }).overrideAttrs
                (oldAttrs: {
                  preBuild = (oldAttrs.preBuild or "") + ''
                    patch -d node_modules/better-sqlite3 -p1 < ${
                      prev.fetchurl {
                        url = "https://github.com/WiseLibs/better-sqlite3/commit/29f2ecd66e9d2b458b9df3110102f683fc35af5f.patch";
                        hash = "sha256-mPsZnrltycEdzUfN079Wt7SGCP9ObsoXx93l+8ZKjxI=";
                      }
                    }
                    patch -d node_modules/nan -p1 < ${
                      prev.fetchpatch {
                        name = "nan-electron-42.patch";
                        url = "https://github.com/nodejs/nan/commit/c54668972803f24695c1002102dfd667a0ac57e5.patch";
                        includes = [
                          "nan_callbacks_12_inl.h"
                          "nan_callbacks_pre_12_inl.h"
                          "nan_implementation_12_inl.h"
                        ];
                        hash = "sha256-r55baqKCi6ooW2WsqB50mv5E7wu83DftJG0bbcZzrjc=";
                      }
                    }
                  '';
                });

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
        };

        modules = [
          # Host-specific entry point
          ./hosts/mingshi/home.nix
        ];
      };

      # `nix fmt` and the CI format gate.
      formatter.${system} = pkgs.writeShellScriptBin "nixfmt" ''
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
          mapfile -t files < <(${pkgs.git}/bin/git ls-files '*.nix' 2>/dev/null || find . -name '*.nix')
        fi
        exec ${pkgs.nixfmt}/bin/nixfmt "''${flags[@]}" "''${files[@]}"
      '';

      # `nix flake check` evaluates every output (incl. the full home config) and
      # runs sandboxed package/native-addon and pure source-boundary checks.
      # The remaining eval/build tests run via `nix run .#test` (tests/ci.sh),
      # while the live-desktop tests stay manual.
      checks.${system} = {
        hmu-regressions = import ./tests/hmu-regressions.nix {
          inherit pkgs;
          home = self.homeConfigurations.${username};
        };
        # Build Koodo and exercise both native addons with the selected Electron.
        # RUN_AS_NODE keeps this check headless and the database stays in memory.
        koodo-reader-electron-compat = pkgs.runCommand "check-koodo-reader-electron-compat" { } ''
          ELECTRON_RUN_AS_NODE=1 ${pkgs.electron_42}/bin/electron <<'JS'
          const assert = require("node:assert/strict");
          const modules = "${pkgs.koodo-reader}/share/lib/koodo-reader/resources/app.asar/node_modules/";
          const Database = require(modules + "better-sqlite3");
          const db = new Database(":memory:");
          assert.equal(db.open, true);
          db.exec("CREATE TABLE smoke (value INTEGER NOT NULL)");
          const insert = db.prepare("INSERT INTO smoke VALUES (?)");
          db.transaction(() => { insert.run(20); insert.run(22); })();
          db.function("double", value => value * 2);
          assert.equal(db.prepare("SELECT double(sum(value)) FROM smoke").pluck().get(), 84);
          db.close();
          assert.equal(db.open, false);
          const cpu = require(modules + "cpu-features")();
          assert.ok(cpu && typeof cpu === "object" && Object.keys(cpu).length > 0);
          console.log("Koodo native addon checks passed with Electron " + process.versions.electron);
          JS
          touch $out
        '';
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
