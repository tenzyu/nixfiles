network: {
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.neko-drive;
  agent = pkgs.buildGoModule {
    pname = "agenttransfer";
    version = "unstable-5c30adb";
    src = pkgs.fetchFromGitHub {
      owner = "shehryarsaroya";
      repo = "agenttransfer";
      rev = "5c30adb67641ab9eca8a43281f72864192f98b5c";
      hash = "sha256-L+HLY3SLjRJ95p0a9ZPlKjinO/1jWNr43ziDUCZcyOc=";
    };
    vendorHash = "sha256-+oA22b0qkqHzEvCgyehWtNO1SAdVFJoVEFM2CiYjsCU=";
    env.CGO_ENABLED = "0";
    patches = [./drive.patch];
    postPatch = ''
      cp ${./drive.go} internal/server/drive.go
      cp ${./drive_test.go} internal/server/drive_test.go
    '';
    subPackages = ["."];
    checkPhase = "go test -count=1 ./internal/server -run '^TestDrive'";
  };
in {
  options.services.neko-drive.enable = lib.mkEnableOption "private AgentTransfer drive";
  config = lib.mkIf cfg.enable {
    users.groups.neko-drive = {};
    users.users.neko-drive = {
      isSystemUser = true;
      group = "neko-drive";
    };
    systemd.services.neko-drive-tailnet =
      (import ../../../networking/_internal/serve.nix {
        inherit config pkgs;
        route = network.tailnetHttpsRoutes.neko-drive;
        label = "Drive";
      })
      // {requisite = ["tailscaled.service" "neko-drive.service"];};
    systemd.services.neko-drive = {
      wantedBy = ["multi-user.target"];
      unitConfig.ConditionPathIsMountPoint = "/var/lib/neko-drive";
      environment = {
        DATA_DIR = "/var/lib/neko-drive";
        ACCOUNTS = "true";
        OPEN_SIGNUP = "false";
        SMTP_ADDR = "off";
        DEV_LOGIN_LINKS = "false";
        HTTP_ADDR = network.endpoints.neko-drive.authority;
        BEHIND_PROXY = "true";
      };
      serviceConfig = {
        User = "neko-drive";
        Group = "neko-drive";
        StateDirectory = "neko-drive";
        StateDirectoryMode = "0700";
        RuntimeDirectory = "neko-drive";
        RuntimeDirectoryPreserve = "restart";
        RuntimeDirectoryMode = "0711";
        UMask = "0077";
        EnvironmentFile = "/etc/neko-drive.env";
        ExecStartPre = "${pkgs.runtimeShell} -ec 'test -n \"$ADMIN_TOKEN\" && test -n \"$PUBLIC_URL\" && test -n \"$STORAGE_QUOTA\"'";
        ExecStart = "${agent}/bin/agenttransfer serve";
        Restart = "on-failure";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateDevices = true;
        PrivateTmp = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
      };
    };
    systemd.services.neko7-mcp = {
      after = ["neko-drive.service"];
      wants = ["neko-drive.service"];
      serviceConfig.BindReadOnlyPaths = lib.mkAfter ["-/run/neko-drive"];
    };
  };
}
