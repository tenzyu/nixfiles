{self, ...}: {
  perSystem = {
    lib,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = hosts.neko5.config;
    server = hosts.neko7.config;
    kernelPkgs = hosts.neko5.pkgs.stable;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-recovery-kernel = let
        recovery = primary.specialisation.neko5-recovery.configuration.boot;
        stock = kernelPkgs.linuxPackages_zen.kernel;
      in
        recovery.kernelPackages.kernel.drvPath
        == stock.drvPath
        && recovery.kernelPatches == []
        && primary.boot.kernelPackages.kernel ? kcache
        && primary.boot.kernelPackages.kernel.drvPath != stock.drvPath;

      neko5-huc =
        primary.hardware.enableRedistributableFirmware
        && lib.all (host: let
          guc = builtins.filter (lib.hasPrefix "i915.enable_guc=") hosts.${host}.config.boot.kernelParams;
        in
          guc
          == (
            if host == "neko5"
            then ["i915.enable_guc=2"]
            else []
          ))
        (lib.attrNames hosts);

      remote-builder-trust =
        lib.all (host: !hosts.${host}.config.nix.settings.accept-flake-config) ["neko5" "neko7"]
        && builtins.length server.users.users.nixbuilder.openssh.authorizedKeys.keys == 1
        && lib.all (key: lib.hasPrefix "restrict,command=" key && lib.hasInfix "-nixfiles-builder-command\" ssh-ed25519 " key)
        server.users.users.nixbuilder.openssh.authorizedKeys.keys
        && lib.elem "nixbuilder" server.nix.settings.trusted-users;
      remote-builder-connection =
        primary.nix.settings.max-jobs
        == 0
        && lib.any (m:
          m.hostName
          == "neko7"
          && m.protocol == "ssh-ng"
          && m.sshUser == "nixbuilder"
          && m.maxJobs == server.nix.settings.max-jobs)
        primary.nix.buildMachines;
    };

    frameworkSuites.configurations.testSshAccessKeysAreScopedToTheirTargetHost = {
      expr = lib.attrNames (lib.filterAttrs (_: host:
          lib.any (key: lib.hasSuffix "neko7-to-neko5" key)
          (host.config.users.users.tenzyu.openssh.authorizedKeys.keys or []))
        self.nixosConfigurations);
      expected = ["neko5"];
    };
  };

  configurations.nixos.neko5.module = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (import ../../hosts/neko5/system/_patches.nix {inherit lib;}) compact;
    hasInventory = builtins.any (p: (p.name or "") == compact.name) config.boot.kernelPatches;
    kernel = config.boot.kernelPackages.kernel;
    requested = pkgs.writeText "runtime.modules" (lib.concatLines kernel.runtimeModules);
  in {
    system.checks = lib.mkBefore (lib.optionals hasInventory [
      (pkgs.runCommand "neko5-runtime-modules" {} ''
        ${pkgs.python3}/bin/python3 ${../../ops/kernel/inventory.py} \
          --compare "${kernel.modules}/lib/modules/${kernel.modDirVersion}" ${requested}
        touch "$out"
      '')
    ]);
  };
}
