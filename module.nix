{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.battlenet;
in
{
  options.programs.battlenet = {
    enable = lib.mkEnableOption "Battle.net, Blizzard's game launcher, running under Wine";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "The battlenet package to install.";
    };

    winePackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      defaultText = lib.literalExpression "pkgs.wineWow64Packages.stagingFull";
      example = lib.literalExpression "pkgs.wineWow64Packages.unstableFull";
      description = ''
        Wine build to run Battle.net with. `null` keeps the package default
        (`wineWow64Packages.stagingFull`). Changing this after the prefix has
        been created can require `battlenet install` to repair it.
      '';
    };

    tuneSystem = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Apply the system settings Blizzard games need under Wine: the 32-bit
        graphics driver set, and a file descriptor limit high enough for Wine's
        esync. Turn this off to manage them yourself.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      (
        if cfg.winePackage == null then cfg.package else cfg.package.override { inherit (cfg) winePackage; }
      )
    ];

    # Battle.net itself and most Blizzard games are 32-bit, so the 32-bit
    # driver set has to be present alongside the 64-bit one.
    hardware.graphics.enable32Bit = lib.mkIf cfg.tuneSystem (lib.mkDefault true);

    # Wine's esync opens one eventfd per synchronisation object and runs into
    # the default soft limit of 1024 quickly. (`vm.max_map_count` needs no
    # help: NixOS already defaults it to 1048576.)
    security.pam.loginLimits = lib.mkIf cfg.tuneSystem [
      {
        domain = "*";
        type = "hard";
        item = "nofile";
        value = "524288";
      }
      {
        domain = "*";
        type = "soft";
        item = "nofile";
        value = "524288";
      }
    ];
  };
}
