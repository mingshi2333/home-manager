{
  description = "Personal home-manager configuration with modular structure";

  inputs = {
    # Standalone Fedora host: nixpkgs-unstable, locked in flake.lock.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # nixGL is vendored in nixgl-noimpure.nix; no impure upstream input.
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      ...
    }:
    let
      system = "x86_64-linux";
      username = "mingshi";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [
          (import ./overlays/compatibility.nix)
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
      lib.validation.${username} = import ./tests/config-snapshot.nix {
        inherit (home) config;
        inherit (pkgs) lib;
      };
      checks.${system} = import ./tests/checks.nix { inherit pkgs home; };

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
