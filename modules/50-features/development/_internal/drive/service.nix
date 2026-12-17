network: {
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.neko-drive;
in {
  options.services.neko-drive.enable = lib.mkEnableOption "private AgentTransfer drive";
  config = lib.mkIf cfg.enable {
    users.groups.neko-drive = {};
    users.users.neko-drive = {
      isSystemUser = true;
      group = "neko-drive";
    };
    systemd.services.neko-drive-tailnet = import ../../../networking/_internal/serve.nix {
      inherit config pkgs;
      route = network.tailnetHttpsRoutes.neko-drive;
      label = "Drive";
      requiresService = ["neko-drive.service"];
    };
    systemd.services.neko-drive = {
      wantedBy = ["multi-user.target"];
      unitConfig.ConditionPathIsMountPoint = "/var/lib/neko-drive";
      environment = {
        DRIVE_SANDBOX_UID = toString config.users.users.neko7-mcp.uid;
        DATA_DIR = "/var/lib/neko-drive";
        ACCOUNTS = "true";
        OPEN_SIGNUP = "false";
        SMTP_ADDR = "off";
        DEV_LOGIN_LINKS = "false";
        HTTP_ADDR = network.endpoints.neko-drive.authority;
        BEHIND_PROXY = "true";
      };
      preStart = ''
        test -n "$ADMIN_TOKEN"
        test -n "$PUBLIC_URL"
        test -n "$STORAGE_QUOTA"
        ${pkgs.coreutils}/bin/install -d -m0711 "$RUNTIME_DIRECTORY/bridge"
      '';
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
        ExecStart = "${lib.getExe pkgs.agenttransfer} serve";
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
      serviceConfig.BindReadOnlyPaths = lib.mkAfter ["-/run/neko-drive/bridge:/run/neko-drive"];
    };
  };
}
