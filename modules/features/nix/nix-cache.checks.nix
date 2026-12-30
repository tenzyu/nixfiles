{
  computeNetwork,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: let
    host = name: self.nixosConfigurations.${name};
    client = (host "neko5").config;
    server = (host "neko7").config;
    shared = (builtins.fromJSON (builtins.readFile ./shared-caches.json)).numtide;
    provision = pkgs.writeShellScript "provision-fixture" (builtins.replaceStrings
      ["/var/lib/nix-cache-signing"] ["$TMPDIR/identity"]
      server.systemd.services.nix-cache-signing.script);
    listenerNixConfig = server.systemd.services.neko7-mcp.environment.NIX_CONFIG;
    selector = client.services.selector4nix;
    cache = computeNetwork.endpoints.nix-cache;
    proxy = selector.settings.server;
    harmonia = server.services.harmonia.cache;
    tailnet = server.services.tailscale.interfaceName;
    toml = (pkgs.formats.toml {}).generate "selector4nix-check.toml" selector.settings;
    mutated =
      (self.debug.extendModules {
        modules = [
          {
            networking.hosts.neko7.endpoints.nix-cache.port = lib.mkForce 15000;
          }
        ];
      }).config.flake.nixosConfigurations;
    changedClient =
      (mutated.neko5.extendModules {
        modules = [{services.selector4nix.settings.server.port = lib.mkForce 15496;}];
      }).config;
    changedServer = mutated.neko7.config;
    trust = cfg:
      lib.getExe (lib.findFirst (p: lib.getName p == "nixfiles-cache-trust")
        (throw "Missing cache enrollment command")
        cfg.environment.systemPackages);
    # The command and /etc file are actual evaluated artifacts, not mock
    # copies of the two extra-substituters lines.
    staticConfig = cfg: cfg.environment.etc."nix/nixfiles-cache.conf".source;
    ingress = cfg: port: let
      iface = cfg.services.tailscale.interfaceName;
    in
      cfg.systemd.sockets.harmonia.socketConfig.ListenStream
      == "0.0.0.0:${toString port}"
      && lib.elem port cfg.networking.firewall.interfaces.${iface}.allowedTCPPorts
      && !(lib.elem port cfg.networking.firewall.allowedTCPPorts)
      && lib.hasInfix "tcp dport ${toString port} drop" cfg.networking.nftables.tables.nix_cache_ingress.content;
    broken =
      ((host "neko7").extendModules {
        modules = [{services.harmonia.cache.settings.bind = lib.mkForce "0.0.0.0:15001";}];
      }).config;
    contract =
      client.local.features.nix-cache-client.enable
      && server.local.features.nix-cache-server.enable
      && !self.nixosConfigurations.neko6.config.local.features.nix-cache-client.enable
      && client.nix.settings.require-sigs
      && server.nix.settings.require-sigs
      && lib.all (
        cfg:
          lib.elem shared.url cfg.nix.settings.extra-substituters
          && lib.elem shared.key cfg.nix.settings.extra-trusted-public-keys
          && cfg.nix.settings.fallback
          && cfg.nix.settings.narinfo-cache-negative-ttl == 30
      ) [client server]
      && lib.any (s: s.url == shared.url) selector.settings.substituters
      && lib.all (line: lib.elem line (lib.splitString "\n" listenerNixConfig)) [
        "require-sigs = true"
        "sandbox = true"
        "sandbox-fallback = false"
        "fallback = true"
        "narinfo-cache-negative-ttl = 30"
      ]
      && selector.enable
      && selector.configureSubstituter == "keep"
      && selector.settings.server.ip == "127.0.0.1"
      && selector.settings.proxy.rewrite_to_target == "upstream"
      && !selector.settings.network.chunked_streaming
      && lib.any (s: s.url == "${cache.url}/") selector.settings.substituters
      && lib.hasInfix "!include /var/lib/nix-cache-client/nix.conf" client.nix.extraOptions
      && client.systemd.services.selector4nix.unitConfig.ConditionPathExists == "/var/lib/nix-cache-client/nix.conf"
      && harmonia.enable
      && harmonia.settings.enable_compression
      && harmonia.signKeyPaths == ["/var/lib/nix-cache-signing/secret"]
      && ingress server cache.port
      && ingress changedServer 15000
      && lib.elem (staticConfig client) client.systemd.services.nix-daemon.restartTriggers
      && lib.elem (staticConfig changedClient) changedClient.systemd.services.nix-daemon.restartTriggers
      && staticConfig client != staticConfig changedClient
      && !(lib.elem cache.port changedServer.networking.firewall.interfaces.${tailnet}.allowedTCPPorts)
      && !(lib.hasInfix "tcp dport ${toString cache.port} drop" changedServer.networking.nftables.tables.nix_cache_ingress.content)
      && lib.any (s: s.url == "http://neko7:15000/") changedClient.services.selector4nix.settings.substituters
      && !(lib.any (s: s.url == "${cache.url}/") changedClient.services.selector4nix.settings.substituters)
      && lib.any (a: !a.assertion && lib.hasPrefix "The cache listener must match" a.message) broken.assertions
      && lib.elem "nix-cache-signing.service" server.systemd.services.harmonia.requires
      && lib.hasInfix "LoadCredential=sign-key-0:/var/lib/nix-cache-signing/secret" server.systemd.units."harmonia.service".text;
  in
    lib.mkIf (system == "x86_64-linux") {
      checks.cache-pipeline = assert lib.assertMsg contract "Nix cache pipeline contract violated";
        pkgs.runCommand "cache-pipeline" {nativeBuildInputs = [pkgs.bash pkgs.nix pkgs.gnugrep pkgs.gnused pkgs.util-linux pkgs.coreutils];} ''
          ${selector.package}/bin/selector4nix --config-file ${toml} check
          bash -n ${./_nix-cache/test-http-cache-pipeline.sh}
          bash ${./_nix-cache/test-cache-trust.sh} ${./_nix-cache/cache-trust.sh}
          export HOME="$TMPDIR/home" NIX_CONF_DIR="$TMPDIR/conf" NIX_USER_CONF_FILES=/dev/null
          unset NIX_CONFIG
          mkdir -p "$HOME" "$NIX_CONF_DIR"
          cat > "$NIX_CONF_DIR/nix.conf" <<CONF
          experimental-features = nix-command
          require-sigs = true
          substituters = https://cache.nixos.org/
          extra-substituters = https://cache.numtide.com
          !include $NIX_CONF_DIR/enrolled.conf
          CONF
          mkdir -m700 "$TMPDIR/identity"
          (
            cd "$TMPDIR/identity"
            ${provision}
            grep -q '^neko7-cache-1:' public
            cp secret original
            cp public expected
            ${provision}
            cmp secret original
            cmp public expected
            rm public
            ${provision}
            cmp public expected
            echo mismatch > public
            if ${provision}; then exit 1; fi
            cmp secret original
            grep -Fx mismatch public
            rm secret
            if ${provision}; then exit 1; fi
            test ! -e secret
            rm public
            touch secret
            if ${provision}; then exit 1; fi
            test ! -s secret
          )
          nix config show > before
          grep -Fx 'substituters = https://cache.nixos.org/ https://cache.numtide.com' before
          key=neko7-cache-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
          verify_enrollment() {
            local program=$1 config=$2 expected=$3
            if "$program" --render wrong-key > /dev/null; then exit 1; fi
            "$program" --render "$key" > record
            grep -Fx '!include /etc/nix/nixfiles-cache.conf' record
            grep -Fx "extra-trusted-public-keys = $key" record
            # Relocate only the /etc path for the hermetic Nix config parser.
            sed "s|/etc/nix/nixfiles-cache.conf|$config|" record > "$NIX_CONF_DIR/enrolled.conf"
            nix config show > after
            grep -Fx "substituters = https://cache.nixos.org/ https://cache.numtide.com $expected" after
            grep -F "$key" after
            grep -Fx 'require-sigs = true' after
          }
          verify_enrollment ${trust client} ${staticConfig client} 'http://127.0.0.1:${toString proxy.port}/?priority=10 ${cache.url}/?priority=90'
          verify_enrollment ${trust changedClient} ${staticConfig changedClient} 'http://127.0.0.1:15496/?priority=10 http://neko7:15000/?priority=90'
          # Removing enrollment removes the cache routes without changing the
          # immutable generation config or the public cache configuration.
          rm "$NIX_CONF_DIR/enrolled.conf"
          nix config show > after
          grep -Fx 'substituters = https://cache.nixos.org/ https://cache.numtide.com' after
          touch "$out"
        '';
    };
}
