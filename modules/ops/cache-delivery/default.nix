{
  config,
  self,
  ...
}: let
  computeNetwork = config.local.compute.network;
  computeIdentity = config.local.compute.identity;
in {
  flake.lib.cacheProducer = {
    hook = ./notify_hook.py;
    script = builtins.readFile ./build-outputs.sh;
  };
  perSystem = {
    pkgs,
    lib,
    config,
    system,
    ...
  }: let
    hooks = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./notify_hook.py ./receive_cache.py ./test_notify_hook.py];
    };
    delivery = cacheInputs:
      import ./_plan.nix {
        inherit lib;
        inherit cacheInputs computeIdentity;
        kernel = primary.boot.kernelPackages.kernel;
        rom = config.packages.operator-rom;
        inherit (computeNetwork) endpoints;
      };
    primary = self.nixosConfigurations.neko5.config;
    kernelPkgs = self.nixosConfigurations.neko5.pkgs.stable;
    deliveryCheck =
      kernelPkgs.runCommand "ci-cache-producer-delivery" {
        nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.jq kernelPkgs.gitMinimal];
      } ''
        python3 -B ${hooks}/test_notify_hook.py
        export fixture_requests='${builtins.toJSON
          (delivery {
            jay = null;
            extra = null;
          }).requests}'
        bash ${./test-build-outputs.sh} ${./build-outputs.sh}
        touch "$out"
      '';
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
        text = ''exec python3 -B ${./receive_cache.py} "$@"'';
      };
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      cache-producer =
        (kernelPkgs.linkFarm "ci-cache-producer" {
          kernel = config.checks.kernel-tools;
          delivery = deliveryCheck;
        }).overrideAttrs (old: {
          passthru = old.passthru // delivery config.cacheInputs;
        });
    };
  };
}
