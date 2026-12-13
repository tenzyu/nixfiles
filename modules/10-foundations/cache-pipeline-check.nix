{self, ...}: {
  perSystem = {pkgs, lib, system, ...}: let
    client = self.nixosConfigurations.neko5.config;
    server = self.nixosConfigurations.neko7.config;
    selector = client.services.selector4nix;
    harmonia = server.services.harmonia.cache;
    tailnet = server.services.tailscale.interfaceName;
    toml = (pkgs.formats.toml {}).generate "selector4nix-check.toml" selector.settings;
    contract =
      client.local.features.nix-cache-client.enable
      && server.local.features.nix-cache-server.enable
      && !self.nixosConfigurations.neko6.config.local.features.nix-cache-client.enable
      && client.nix.settings.require-sigs
      && server.nix.settings.require-sigs
      && selector.enable
      && selector.configureSubstituter == "keep"
      && selector.settings.server.ip == "127.0.0.1"
      && selector.settings.proxy.rewrite_to_target == "upstream"
      && !selector.settings.network.chunked_streaming
      && lib.any (s: s.url == "http://neko7:5000/") selector.settings.substituters
      && lib.hasInfix "!include /var/lib/nix-cache-client/nix.conf" client.nix.extraOptions
      && client.systemd.services.selector4nix.unitConfig.ConditionPathExists == "/var/lib/nix-cache-client/nix.conf"
      && harmonia.enable
      && harmonia.settings.enable_compression
      && harmonia.signKeyPaths == ["/var/lib/nix-cache-signing/secret"]
      && lib.elem 5000 server.networking.firewall.interfaces.${tailnet}.allowedTCPPorts
      && !(lib.elem 5000 server.networking.firewall.allowedTCPPorts)
      && lib.hasInfix "tcp dport 5000 drop" server.networking.nftables.tables.nix_cache_ingress.content
      && lib.elem "nix-cache-signing.service" server.systemd.services.harmonia.requires
      && lib.hasInfix "LoadCredential=sign-key-0:/var/lib/nix-cache-signing/secret" server.systemd.units."harmonia.service".text;
  in lib.mkIf (system == "x86_64-linux") {
    checks.cache-pipeline =
      assert lib.assertMsg contract "Nix cache pipeline contract violated";
      pkgs.runCommand "cache-pipeline" {nativeBuildInputs = [pkgs.bash pkgs.nix pkgs.gnugrep];} ''
        ${selector.package}/bin/selector4nix --config-file ${toml} check
        bash -n ${../../tools/operator/cache-trust.sh}
        bash -n ${../../tools/operator/test-http-cache-pipeline.sh}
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
        nix config show > before
        grep -F 'substituters = https://cache.nixos.org/ https://cache.numtide.com' before
        cat > "$NIX_CONF_DIR/enrolled.conf" <<CONF
        extra-substituters = http://127.0.0.1:5496/?priority=10 http://neko7:5000/?priority=90
        extra-trusted-public-keys = neko7-cache-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
        CONF
        nix config show > after
        grep -Fx 'substituters = https://cache.nixos.org/ https://cache.numtide.com http://127.0.0.1:5496/?priority=10 http://neko7:5000/?priority=90' after
        grep -F 'neko7-cache-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' after
        grep -Fx 'require-sigs = true' after
        touch "$out"
      '';
  };
}
