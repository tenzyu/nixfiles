{
  flake.modules.homeManager.packages-common = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.packages-common.enable {
      home.packages = with pkgs; [
        bat
        bitwarden-cli
        dust
        eza
        fd
        glow
        ripgrep
        tealdeer
        xdg-ninja

        unzip
        python3
        coreutils
        gnutar
        usbutils
      ];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.packagesCommon = let
      inherit (leafFixture) hm has offPkg;
      common = hm ["packages-common"] {};
      onlyXclip = hm ["xclip"] {};
    in {
      expr = {
        bat = has "bat" common.home.packages;
        fd = has "fd" common.home.packages;
        xclip = has "xclip" common.home.packages;
        standaloneXclip = has "xclip" onlyXclip.home.packages;
        off = offPkg "bat";
      };
      expected = {
        bat = true;
        fd = true;
        off = true;
        standaloneXclip = true;
        xclip = false;
      };
    };
  };
}
