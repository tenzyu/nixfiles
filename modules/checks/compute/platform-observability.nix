{lib, ...}: {
  perSystem = {config, ...}: let
    computeFixture = config.hostFixtures.compute;
  in {
    frameworkSuites.native-policy = let
      enabled = computeFixture.host.config;
    in {
      testObservabilityFollowsNativeListenerPorts = {
        expr = let
          changed =
            (computeFixture.host.extendModules {
              modules = [
                {
                  services.prometheus = {
                    port = lib.mkForce 19090;
                    exporters = {
                      node.port = lib.mkForce 19100;
                      blackbox.port = lib.mkForce 19115;
                      nvidia-gpu.port = lib.mkForce 19835;
                    };
                  };
                  virtualisation.incus.preseed.config."core.metrics_address" = lib.mkForce "127.0.0.1:18444";
                }
              ];
            }).config;
          observe = host: let
            job = name:
              lib.findFirst (j: j.job_name == name)
              (throw "Missing scrape job: ${name}")
              host.services.prometheus.scrapeConfigs;
            targets = name: lib.concatMap (s: s.targets) (job name).static_configs;
            relay = name:
              (lib.findFirst (r: (r.target_label or "") == "__address__")
                (throw "Missing blackbox relay")
                (job name).relabel_configs).replacement;
          in {
            self = targets "prometheus";
            node = targets "host";
            gpu = targets "gpu";
            incus = targets "incus";
            relays = map relay ["preview-gateway" "t3-control-plane"];
            datasource = (builtins.head host.services.grafana.provision.datasources.settings.datasources).url;
            whitelist = host.services.grafana.settings.security.data_source_proxy_whitelist;
            preview = targets "preview-gateway";
          };
        in {
          baseline = observe enabled;
          mutated = observe changed;
        };
        expected = {
          baseline = {
            self = ["127.0.0.1:9090"];
            node = ["127.0.0.1:9100"];
            gpu = ["127.0.0.1:9835"];
            incus = ["127.0.0.1:8444"];
            relays = ["127.0.0.1:9115" "127.0.0.1:9115"];
            datasource = "http://127.0.0.1:9090";
            whitelist = ["127.0.0.1:9090"];
            preview = ["127.0.0.1:18080"];
          };
          mutated = {
            self = ["127.0.0.1:19090"];
            node = ["127.0.0.1:19100"];
            gpu = ["127.0.0.1:19835"];
            incus = ["127.0.0.1:18444"];
            relays = ["127.0.0.1:19115" "127.0.0.1:19115"];
            datasource = "http://127.0.0.1:19090";
            whitelist = ["127.0.0.1:19090"];
            preview = ["127.0.0.1:18080"];
          };
        };
      };
    };
  };
}
