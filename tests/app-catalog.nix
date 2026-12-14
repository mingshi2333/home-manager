{ pkgs }:
let
  engine = import ../lib/nixgl-wrapper.nix {
    inherit pkgs;
    config = {
      home.homeDirectory = "/tmp/home";
      xdg.userDirs.download = "/tmp/home/Downloads";
    };
    fcitxEnv = { };
    nixGLBin = pkgs.writeShellScript "test-nixgl" ''exec "$@"'';
  };
  dummy = pkgs.writeShellScriptBin "dummy" ''
    if [ "$#" -gt 0 ]; then printf '%s\n' "$@"; fi
    printf '%s\n' "''${PROBE:-}"
  '';
  app =
    extra:
    engine.standardApp (
      {
        pkg = dummy;
        binary = "dummy";
        categories = [ "Utility" ];
      }
      // extra
    );
  catalog = apps: engine.buildCatalog { inherit apps; };
  succeeds = value: (builtins.tryEval (builtins.deepSeq value true)).success;
  base = {
    alpha = app { mimeTypes = [ "application/example" ]; };
    beta = app { mimeTypes = [ "application/example" ]; };
  };
  probeEnv = "space 'quote' $HOME; $(printf injected)";
  probeFlags = [
    "--label=a b"
    "$(printf injected)"
    "a'b"
    "\"quoted\""
  ];
  probe =
    (catalog {
      probe = app {
        platform = "x11";
        extraEnv.PROBE = probeEnv;
        extraFlags = probeFlags;
      };
    }).packages;
  waylandProbe =
    toolkit:
    builtins.head
      (catalog {
        wayland = app {
          platform = "wayland";
          inherit toolkit;
        };
      }).packages;
in
assert (catalog base).appInventory.alpha.health == "unknown";
assert (catalog { disabled = app { enable = false; }; }).enabledApps == [ ];
assert !(catalog { disabled = app { enable = false; }; }).appInventory.disabled.enable;
assert
  (catalog base).mimeAssociations."application/example" == [
    "alpha.desktop"
    "beta.desktop"
  ];
assert
  !(succeeds (
    engine.buildCatalog {
      apps = base;
      enabledApps = [ "typo" ];
    }
  ));
assert
  !(succeeds
    (catalog {
      alpha = app { name = "same"; };
      beta = app { name = "same"; };
    }).enabledApps
  );
assert
  !(succeeds
    (catalog {
      alpha = app { aliases = [ "shared" ]; };
      beta = app { aliases = [ "shared" ]; };
    }).shellAliases
  );
assert !(succeeds (catalog { broken = app { compatibility.health = "typo"; }; }).appInventory);
assert
  !(succeeds
    (catalog {
      broken = app {
        aliases = [
          "same"
          "same"
        ];
      };
    }).shellAliases
  );
assert !(succeeds (catalog { broken = app { aliases = [ "../escape" ]; }; }).shellAliases);
assert !(succeeds (catalog { broken = app { platform = "typo"; }; }).packages);
assert !(succeeds (catalog { broken = app { toolkit = "typo"; }; }).packages);
assert
  (engine.buildCatalog {
    apps = base;
    enabledApps = [ "beta" ];
  }).enabledApps == [ "beta" ];
assert
  (engine.buildCatalog {
    apps = base;
    enabledApps = [ ];
  }).packages == [ ];
assert
  builtins.attrNames
    (engine.buildCatalog {
      apps = base;
      enabledApps = [ ];
    }).appInventory == [
    "alpha"
    "beta"
  ];
pkgs.runCommand "check-app-catalog" { } ''
  mapfile -t actual < <(${builtins.head probe}/bin/probe)
  expected=(${pkgs.lib.escapeShellArgs (probeFlags ++ [ probeEnv ])})
  test "''${#actual[@]}" -eq "''${#expected[@]}"
  for index in "''${!expected[@]}"; do
    test "''${actual[$index]}" = "''${expected[$index]}"
  done
  mapfile -t native < <(${waylandProbe "generic"}/bin/wayland)
  test "''${#native[@]}" -eq 1
  test -z "''${native[0]}"
  mapfile -t electron < <(${waylandProbe "electron"}/bin/wayland)
  test "''${electron[0]}" = '--ozone-platform-hint=wayland'
  test "''${electron[1]}" = '--enable-wayland-ime'
  test "''${#electron[@]}" -eq 3
  touch "$out"
''
