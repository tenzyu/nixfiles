{inputs, self, ...}: {
  flake.modules.homeManager.skwir = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.programs.skwir;
    package = self.packages.${pkgs.stdenv.hostPlatform.system}.skwir.override {
      fileChooser = cfg.fileChooser.enable;
      inherit (cfg) defaultFileManager;
    };
  in {
    imports = [(import "${inputs.skwir}/tools/package/nix/home-manager.nix" {packages = {};})];
    config = lib.mkIf config.local.features.skwir.enable {
      programs.skwir = {
        enable = true;
        package = lib.mkDefault package;
        fileChooser.enable = lib.mkDefault false;
        defaultFileManager = lib.mkDefault false;
        checkSettings = lib.mkDefault true;
      };
    };
  };
}
