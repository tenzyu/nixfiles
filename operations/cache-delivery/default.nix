{
  self,
  computeNetwork,
  ...
}: {
  flake.lib.cacheProducer = {
    hook = ./notify_hook.py;
    script = builtins.readFile ./build-outputs.sh;
    mounts = import ../kernel/cache.nix;
  };
  perSystem = {
    pkgs,
    lib,
    config,
    system,
    ...
  }: let
    identity = ../../modules/hosts/neko7/network/identity.json;
    hooks = lib.fileset.toSource {
      root = ../..;
      fileset = lib.fileset.unions [identity ./notify_hook.py ./receive_cache.py ./test_notify_hook.py];
    };
    kernelTests = lib.fileset.toSource {
      root = ../kernel;
      fileset = lib.fileset.fileFilter (f: f.hasExt "py" || f.hasExt "sh") ../kernel;
    };
    delivery = cacheInputs:
      import ./plan.nix {
        inherit lib;
        inherit cacheInputs;
        kernel = primary.boot.kernelPackages.kernel;
        rom = config.packages.operator-rom;
        inherit (computeNetwork) endpoints;
      };
    primary = self.nixosConfigurations.neko5.config;
    kernelPkgs = self.nixosConfigurations.neko5.pkgs.stable;
  in {
    options.cacheInputs = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.package;
      default = {};
      description = "Additional named outputs requested alongside the kernel.";
    };
    config.packages = lib.optionalAttrs (system == "x86_64-linux") {
      cache-delivery = pkgs.writeShellApplication {
        name = "cache-delivery";
        runtimeInputs = [pkgs.nix pkgs.gitMinimal pkgs.tailscale pkgs.python3];
        text = ''exec python3 -B ${lib.fileset.toSource {
            root = ../..;
            fileset = lib.fileset.unions [identity ./receive_cache.py];
          }}/operations/cache-delivery/receive_cache.py "$@"'';
      };
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      cache-producer = assert import ../../operations/kernel/test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.jq kernelPkgs.util-linux];
          passthru = delivery config.cacheInputs;
        } ''
          for test in ${kernelTests}/test*.py; do python3 -B "$test"; done
          for test in ${kernelTests}/test-*.sh; do bash "$test"; done
          python3 -B ${hooks}/operations/cache-delivery/test_notify_hook.py
          export fixture_requests='${builtins.toJSON
            (delivery {
              jay = null;
              extra = null;
            }).requests}'
          bash ${./test-build-outputs.sh} ${./build-outputs.sh}
          touch "$out"
        '';
    };
  };
}
