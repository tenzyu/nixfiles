{
  inputs,
  lib,
  ...
}: {
  flake.modules.homeManager.opencode-neko7-service = {
    config,
    lib,
    pkgs,
    ...
  }: let
    opencode = inputs.nixpkgs-opencode.legacyPackages.${pkgs.stdenv.hostPlatform.system}.opencode;
    inherit (config.home) homeDirectory profileDirectory;
    runtimePath = lib.concatStringsSep ":" (lib.unique [
      "${config.xdg.stateHome}/nix/profile/bin"
      "/run/current-system/sw/bin"
      "${profileDirectory}/bin"
      "${lib.getBin pkgs.ripgrep}/bin"
    ]);
  in {
    # Review-only migration candidate. Do not enable while the existing
    # manually managed unit owns this name and port.
    config = lib.mkIf config.local.features.opencode-neko7-service.enable {
      assertions = [
        {
          assertion = opencode.version == "2.2.1";
          message = "opencode-neko7-service requires the reviewed OpenCode 2.2.1 package; see docs/cookbook/opencode-service.md";
        }
      ];
      systemd.user.services.opencode-neko7-persistent = {
        Unit = {
          Description = "OpenCode v2 development server";
          After = ["network-online.target"];
        };
        Service = {
          WorkingDirectory = "${homeDirectory}/dev/tenzyudotcom";
          EnvironmentFile = "${homeDirectory}/dev/opencode-mission-20261102/server.env";
          Environment = ["PATH=${runtimePath}"];
          ExecStart = "${lib.getExe opencode} serve --hostname 127.0.0.1 --port 4096";
          Restart = "on-failure";
          RestartSec = 5;
          MemoryAccounting = true;
          TasksAccounting = true;
          TasksMax = 38450;
          LimitNOFILE = 524288;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.opencodePaths = let
      inherit (leafFixture) hm homeOff;
      # The optional service is deliberately not started. Assert native
      # path propagation on a renamed standalone user and absence when disabled.
      renamed = hm ["opencode-neko7-service"] {
        home.username = lib.mkForce "renamed";
        home.homeDirectory = lib.mkForce "/fixture/renamed";
        xdg.stateHome = "/fixture/state";
      };
      opencode = renamed.systemd.user.services.opencode-neko7-persistent.Service;
    in {
      expr = {
        inherit (opencode) WorkingDirectory EnvironmentFile;
        nativePath = lib.hasPrefix "PATH=/fixture/state/nix/profile/bin:/run/current-system/sw/bin:/fixture/renamed/.nix-profile/bin:" (builtins.head opencode.Environment);
        loopback = lib.hasSuffix " serve --hostname 127.0.0.1 --port 4096" (builtins.head opencode.ExecStart);
        disabled = !(homeOff.systemd.user.services ? opencode-neko7-persistent);
      };
      expected = {
        WorkingDirectory = "/fixture/renamed/dev/tenzyudotcom";
        EnvironmentFile = "/fixture/renamed/dev/opencode-mission-20261102/server.env";
        nativePath = true;
        loopback = true;
        disabled = true;
      };
    };
  };
}
