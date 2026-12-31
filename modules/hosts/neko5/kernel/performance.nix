{self, ...}: let
  manifest = ./neko5.modules;
in {
  local.kernelTarget = {
    host = "neko5";
    manifest = self.inputs.nixpkgs.lib.path.removePrefix ../../../../. manifest;
  };
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    extendModules,
    ...
  }: let
    kernelPkgs = pkgs.stable;
    profile = import ./profile.nix;
    policy = import ../../../ops/kernel/_profile.nix {
      inherit lib profile;
      inherit (config) boot;
      observed = lib.splitString "\n" (lib.removeSuffix "\n" (builtins.readFile manifest));
    };
    inherit (import ./_patches.nix {inherit lib;}) basePatches compact;
    patches = basePatches ++ [compact];
    hasInventory = builtins.any (p: (p.name or "") == compact.name) config.boot.kernelPatches;
    tuned = builtins.any (p: !builtins.elem (p.name or "") (map (patch: patch.name) patches)) config.boot.kernelPatches;
    mounts = self.lib.kernelCacheMounts;
    codec = "${kernelPkgs.python3}/bin/python3 ${self.lib.kernelSeed}";
    baseline =
      (extendModules {
        modules = [{boot.kernelPatches = lib.mkForce patches;}];
      }).config.boot.kernelPackages.kernel;
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = kernelPkgs.linuxPackages_zen.extend (_: prev: {
        kernel = import ../../../ops/kernel/_build.nix {
          inherit lib kernelPkgs policy profile mounts codec;
          inherit (prev) kernel;
          cache =
            if tuned
            then {
              sharedDir = "''";
              manualDir = "''";
              seedSource = baseline.kcache;
            }
            else {
              sharedDir = mounts.shared;
              manualDir = mounts.manual;
              seedSource = mounts.wire;
            };
        };
      });
      boot.kernelPatches = patches;
      # Intel 8086:02ed uses xhci_pci. The compact kernel omits AMD Promontory 21.
      boot.initrd.availableKernelModules.xhci_pci_prom21 = lib.mkIf hasInventory (lib.mkForce false);
      specialisation.neko5-recovery.configuration = {
        boot.kernelPackages = lib.mkForce kernelPkgs.linuxPackages_zen;
        boot.kernelPatches = lib.mkForce [];
      };
    };
  };
}
