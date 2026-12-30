{
  inputs,
  computeNetwork,
  computeIdentity,
  ...
}: let
  unit = "t3code-${computeIdentity.host}";
  endpoint = computeNetwork.endpoints.t3code;
in {
  perSystem = {
    system,
    config,
    lib,
    ...
  }: {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        pkgs = inputs.nixpkgs.legacyPackages.${system};
        t3code = pkgs.t3code.override {
          enableCodex = false;
          enableOpencode = false;
        };
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths = [t3code pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };

  flake.modules.homeManager.t3code-neko7 = {
    config,
    lib,
    ...
  }: let
    # This native Nix profile is updated independently of NixOS/HM. Keep
    # the incumbent unit identity, HOME, port and provider discovery.
    profile = config.local.t3code.profile;
  in {
    options.local.t3code.profile = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${config.xdg.stateHome}/nix/profiles/t3-runtime";
      description = "Native T3 profile used by the service and host activation check.";
    };

    config = lib.mkIf config.local.features.t3code-neko7.enable {
      home.sessionPath = ["${profile}/bin"];

      # A separate unit avoids overwriting T3's own t3code.service or the
      # existing, manually managed OpenCode service on neko7.
      systemd.user.services.${unit} = {
        Unit = {
          Description = "T3 Code control plane (${computeIdentity.host})";
          After = ["network-online.target"] ++ lib.optional (config.systemd.user.services ? headroom) "headroom.service";
        };
        Service = {
          Type = "simple";
          WorkingDirectory = config.home.homeDirectory;
          ExecStart = "${profile}/bin/t3 serve";
          Environment = [
            "T3CODE_HOST=${endpoint.address}"
            "T3CODE_PORT=${toString endpoint.port}"
            "T3CODE_TELEMETRY_ENABLED=false"
            # Provider discovery happens in the non-interactive systemd
            # environment, not the user's interactive shell.
            "PATH=${profile}/bin:/run/current-system/sw/bin:/etc/profiles/per-user/${config.home.username}/bin"
          ];
          UMask = "0077";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };
}
