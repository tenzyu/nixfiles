{config, ...}: {
  _module.args.computeIdentity = builtins.fromJSON (builtins.readFile ./identity.json);
  _module.args.computeNetwork = config.networking.hosts.neko7;

  networking.hosts.neko7 = {
    interfaces.mcp = {
      interface = "mcp0";
      address = "10.254.0.1";
      prefixLength = 32;
      hostname = "mcp.neko7.internal";
    };

    bridges = {
      incus-production = {
        interface = "incusbr0";
        gateway = "10.77.40.1/24";
        cidr = "10.77.40.0/24";
      };
      incus-lab = {
        interface = "incuslab0";
        gateway = "10.77.41.1/24";
        cidr = "10.77.41.0/24";
      };
    };

    links = {
      ark = {
        hostAddress = "10.77.10.1";
        localAddress = "10.77.10.2";
      };
      rust = {
        hostAddress = "10.77.20.1";
        localAddress = "10.77.20.2";
      };
      minecraft = {
        hostAddress = "10.77.30.1";
        localAddress = "10.77.30.2";
      };
    };

    endpoints = {
      t3code.port = 3773;
      headroom.port = 8787;
      codex-lb.port = 2455;
      preview-gateway.port = 18080;
      incus-api = {
        port = 8443;
        scheme = "https";
      };
      mcp = {
        bind = "mcp";
        port = 18788;
      };
      kernel-notify = {
        bind = "tailnet";
        port = 5001;
      };
      nix-cache = {
        bind = "tailnet";
        port = 5000;
      };
    };

    # A declaration does not install or publish a Serve route.
    tailnetHttpsRoutes.t3code = {
      endpoint = "t3code";
      port = 8445;
    };
  };
}
