{
  config,
  lib,
  ...
}: let
  computeIdentity = config.local.compute.identity;
in {
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    release = name: {
      inherit name;
      image = "${computeIdentity.deploymentPrefix}-${name}-image";
      guest = "${computeIdentity.deploymentPrefix}-${name}-system";
      check = "personal-workload-${name}";
    };
    entries = map release (lib.attrNames config.workloads);
    builds = map outputs entries;
    outputs = entry: let
      workload = config.workloads.${entry.name};
      build = import ./_incus-image.nix {
        inherit (computeIdentity) deploymentPrefix;
        inherit system;
        inherit (entry) name;
        inherit (workload) nixpkgs module;
      };
      pkgs = workload.nixpkgs.legacyPackages.${system};
    in {
      packages.${entry.image} = build.image;
      packages.${entry.guest} = build.system;
      deferredChecks.${entry.check} = {
        runBy = "compute-host";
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
      checks.workload-images =
        pkgs.runCommand "workload-images" {
          passthru.workloads = entries;
          nativeBuildInputs = [pkgs.just pkgs.nix pkgs.jq];
        } ''
          export HOME="$TMPDIR/home" NIX_STATE_DIR="$TMPDIR/nix-state"
          export NIX_CONFIG="experimental-features = nix-command flakes
          store = $TMPDIR/store"
          mkdir -p "$HOME" operations/kernel
          cp ${../../justfile} justfile
          cp ${../../operations/kernel/justfile} operations/kernel/justfile
          cat > flake.nix <<'EOF'
          {
            outputs = _: {
              checks.x86_64-linux.workload-images.workloads = [{name = "family-photos";}];
              packages.x86_64-linux.neko7-unrelated-image = {};
            };
          }
          EOF
          just images > names
          diff -u <(echo family-photos) names
          touch "$out"
        '';
    };
  };
}
