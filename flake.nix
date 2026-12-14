{
  description = "Blizzard's Battle.net launcher, packaged for NixOS via Wine";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];

      # Battle.net is unfree (Blizzard's EULA), so this flake's own outputs are
      # built against a nixpkgs that allows it. Consumers using `overlays` or
      # `nixosModules` keep their own nixpkgs config and need
      # `nixpkgs.config.allowUnfree` (or an allowUnfreePredicate) themselves.
      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (pkgsFor system));
    in
    {
      overlays.default = final: _prev: {
        battlenet = final.callPackage ./package.nix { };
      };

      packages = forAllSystems (pkgs: rec {
        battlenet = pkgs.callPackage ./package.nix { };
        default = battlenet;
      });

      apps = forAllSystems (pkgs: rec {
        battlenet = {
          type = "app";
          program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.battlenet}/bin/battlenet";
          meta.description = "Start Battle.net, installing it into its Wine prefix on first run";
        };
        default = battlenet;
      });

      nixosModules = rec {
        battlenet = import ./module.nix;
        default = battlenet;
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            pkgs.nixfmt-tree
            pkgs.shellcheck
            pkgs.winetricks
          ];
        };
      });

      checks = forAllSystems (pkgs: {
        package = self.packages.${pkgs.stdenv.hostPlatform.system}.battlenet;

        shellcheck = pkgs.runCommand "battlenet-shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          shellcheck --shell=bash --exclude=SC2016 ${./battlenet.sh}
          touch $out
        '';

        desktop-file =
          pkgs.runCommand "battlenet-desktop-file" { nativeBuildInputs = [ pkgs.desktop-file-utils ]; }
            ''
              desktop-file-validate ${./battlenet.desktop}
              touch $out
            '';
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
