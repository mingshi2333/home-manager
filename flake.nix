{
  description = "Personal home-manager configuration with modular structure";

  inputs = {
    # Standalone Fedora host: nixpkgs-unstable, locked in flake.lock.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Keep Gear Lever and its DwarFS dependency on the same tested package set.
    gearlever-nixpkgs.url = "github:NixOS/nixpkgs/19cfded70b91ca0981373973c5b1efffdd4d6647";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # nixGL is vendored in nixgl-noimpure.nix; no impure upstream input.
  };

  outputs =
    {
      self,
      nixpkgs,
      gearlever-nixpkgs,
      home-manager,
      ...
    }:
    let
      system = "x86_64-linux";
      username = "mingshi";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [
          (_final: _prev: { gearlever = gearlever-nixpkgs.legacyPackages.${system}.gearlever; })
        ];
        # HM merges its nixpkgs.config from home.nix before importing its own
        # package set. Keep the unfree policy in that single owning module.
      };
      home = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = { inherit username; };
        modules = [ ./hosts/mingshi/home.nix ];
      };
      tooling = import ./ops { inherit pkgs; };
    in
    {
      packages.${system}.home-manager = home-manager.packages.${system}.home-manager;
      homeConfigurations.${username} = home;
      formatter.${system} = tooling.formatter;
      apps.${system} = tooling.apps;

      # One small, non-secret projection shared by all generated-config tests.
      lib.validation.${username} = import ./tests/config-snapshot.nix { config = home.config; };
      checks.${system} =
        (import ./tests/checks.nix {
          inherit pkgs home;
          src = self;
        })
        // {
          hmu-regressions = import ./tests/hmu-regressions.nix { inherit pkgs home; };
        };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          nixfmt
          shellcheck
          ripgrep
          jq
        ];
      };
    };
}
