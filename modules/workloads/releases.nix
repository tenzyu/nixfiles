{lib, ...}: {
  perSystem = {
    config,
    system,
    ...
  }: let
    release = name: {
      inherit name;
      image = "neko7-${name}-image";
      guest = "neko7-${name}-system";
      check = "personal-workload-${name}";
    };
    entries = map release (lib.attrNames config.workloads);
    builds = map outputs entries;
    outputs = entry: let
      workload = config.workloads.${entry.name};
      build = import ./_incus-image.nix {
        inherit system;
        inherit (entry) name;
        inherit (workload) nixpkgs module;
      };
      pkgs = workload.nixpkgs.legacyPackages.${system};
    in {
      packages.${entry.image} = build.image;
      packages.${entry.guest} = build.system;
      deferredChecks.${entry.check} = {
        reason = "${entry.name} workload VM";
        check = pkgs.testers.runNixOSTest (workload.test {inherit pkgs;} // {name = entry.check;});
      };
    };
  in {
    options.workloads = lib.mkOption {
      default = {};
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          nixpkgs = lib.mkOption {type = lib.types.raw;};
          module = lib.mkOption {type = lib.types.deferredModule;};
          test = lib.mkOption {type = lib.types.functionTo lib.types.attrs;};
        };
      });
    };
    config = {
      packages = lib.mkMerge (map (x: x.packages) builds);
      deferredChecks = lib.mkMerge (map (x: x.deferredChecks) builds);
      _module.args.workloadPlan = entries;
    };
  };
}
