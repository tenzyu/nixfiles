{config, ...}: let
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork.endpoints) headroom codex-lb;
in {
  flake.modules.user.headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (import ./_headroom/runtime.nix {inherit lib pkgs;}) package probe readyFile runtimeDirectory;
    cli = lib.getExe package;
  in {
    config = lib.mkIf config.local.features.headroom.enable {
      home.packages = [package];
      systemd.user.services.headroom = {
        Unit.Description = "Headroom proxy for the tenzyu Codex provider";
        Service = {
          Environment = [
            "HEADROOM_OFFLINE=1"
            "HEADROOM_PROTECT_RECENT=4"
            "HEADROOM_DISABLE_KOMPRESS=1"
            "HEADROOM_SKIP_UPSTREAM_CHECK=1"
          ];
          ExecStart = "${cli} proxy --host ${headroom.address} --port ${toString headroom.port} --openai-api-url ${codex-lb.url} --stateless --no-cache --no-rate-limit --no-subscription-tracking";
          RuntimeDirectory = runtimeDirectory;
          UMask = "0077";
          ExecStartPost = "${probe} --retry 30 --retry-connrefused --retry-delay 1 -o %t/${readyFile} ${headroom.url}/readyz";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };
}
