# Entry point for non-flake use:
#   nix-build -A battlenet
{
  pkgs ? import <nixpkgs> { },
}:
{
  battlenet = pkgs.callPackage ./package.nix { };
  nixosModule = ./module.nix;
}
