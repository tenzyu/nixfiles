{config, ...}: let
  endpoint = config.networking.hosts.neko7.endpoints.t3code;
in {
  flake.modules.nixos.platform-observability = {config, lib, helpers, ...}: {
    config = lib.mkIf (config.local.features.platform-observability.enable
      && helpers.userNamesWithFeature "t3code-neko7" config != []) {
    services.prometheus.scrapeConfigs = [{
      job_name = "t3-control-plane";
      metrics_path = "/probe";
      params.module = ["http_ok"];
      static_configs = [{targets = ["${endpoint.url}/"];}];
      relabel_configs = [
        {source_labels = ["__address__"]; target_label = "__param_target";}
        {source_labels = ["__param_target"]; target_label = "instance";}
        {target_label = "__address__"; replacement = "127.0.0.1:${toString config.services.prometheus.exporters.blackbox.port}";}
      ];
    }];
    };
  };
}
