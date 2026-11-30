let
  networks = (import ../../../00-hosts/neko7/_internal/network.nix).games;
in {
  ark = {
    key = "ark";
    user = "game-ark";
    uid = 27007;
    gid = 27007;
    home = "/var/lib/game-containers/ark";
    gameDir = "/srv/ark";
    containerName = "neko7-ark";
    guestService = "ark-survival-evolved";
    backupSource = "server/ShooterGame/Saved";
    inherit (networks.ark) hostAddress localAddress;
    tailscaleHostname = "neko7-ark";

    udpPorts = [
      7777
      7778
      27015
    ];

    tcpPorts = [
      # ARK RCON / optional browser RCON UI.
      # Tailscale policy should expose these to owner/admin only.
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
    containerName = "neko7-rust";
    guestService = "rust-dedicated";
    backupSource = "server/server";
    inherit (networks.rust) hostAddress localAddress;
    tailscaleHostname = "neko7-rust";

    udpPorts = [
      # Rust game / query.
      28015
      28017
    ];

    tcpPorts = [
      # Rust RCON / Rust+.
      # Tailscale policy should expose these to owner/admin only.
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
    containerName = "neko7-mc";
    guestService = "minecraft-server-survival";
    backupSource = "survival";
    inherit (networks.minecraft) hostAddress localAddress;
    tailscaleHostname = "neko7-minecraft";
    autoStart = true;
    udpPorts = [];
    tcpPorts = [25565];
  };
}
