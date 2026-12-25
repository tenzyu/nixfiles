{config, ...}: let
  target = config.networking.hosts.neko7.endpoints.t3code.url;
in {
  configurations.nixos.neko7.module = {config, ...}: let
    probe = import ../../50-features/monitoring/_internal/probe.nix config.services.prometheus.exporters.blackbox;
  in {
    services.prometheus.scrapeConfigs = [(probe "t3-control-plane" "http_ok" "${target}/")];
  };
}
