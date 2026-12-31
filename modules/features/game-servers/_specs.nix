deploymentPrefix: networks: let
  arkName = "${deploymentPrefix}-ark";
  rustName = "${deploymentPrefix}-rust";
in {
  ark = {
    key = "ark";
    user = "game-ark";
    uid = 27007;
    gid = 27007;
    home = "/var/lib/game-containers/ark";
    gameDir = "/srv/ark";
    containerName = arkName;
    guestService = "ark-survival-evolved";
    backupSource = "server/ShooterGame/Saved";
    inherit (networks.ark) hostAddress localAddress;
    tailscaleHostname = arkName;

    udpPorts = [
      7777
      7778
      27015
    ];

    tcpPorts = [
      # External Tailscale ACL must restrict these management ports to owner/admin.
      27020
      4326
      4327
    ];
  };

  rust = {
    key = "rust";
    user = "game-rust";
    uid = 27008;
    gid = 27008;
    home = "/var/lib/game-containers/rust";
    gameDir = "/srv/rust";
    containerName = rustName;
    guestService = "rust-dedicated";
    backupSource = "server/server";
    inherit (networks.rust) hostAddress localAddress;
    tailscaleHostname = rustName;

    udpPorts = [
      28015
      28017
    ];

    tcpPorts = [
      # External Tailscale ACL must restrict these management ports to owner/admin.
      28016
      28082
    ];
  };

  minecraft = {
    key = "minecraft";
    user = "game-minecraft";
    uid = 27009;
    gid = 27009;
    home = "/var/lib/game-containers/minecraft";
    gameDir = "/srv/minecraft";
    containerName = "${deploymentPrefix}-mc";
    guestService = "minecraft-server-survival";
    backupSource = "survival";
    inherit (networks.minecraft) hostAddress localAddress;
    tailscaleHostname = "${deploymentPrefix}-minecraft";
    autoStart = true;
    udpPorts = [];
    tcpPorts = [25565];
  };
}
