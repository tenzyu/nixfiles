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
    imagePaths = ["modules/workloads/"];
    artifact = paths: {
      paths = imagePaths ++ paths;
      caches = ["numtide"];
    };
    artifacts = {
      "${computeIdentity.deploymentPrefix}-minecraft-system" = artifact ["modules/features/game-servers/"];
      neko7-t3-runtime = artifact ["modules/features/t3code/" "modules/features/antigravity/" "modules/features/agent-harness/"];
      neko7-splitcast-runtime = (artifact ["modules/features/splitcast/"]) // {caches = ["numtide" "splitcast"];};
    };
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
          test = lib.mkOption {
            type = lib.types.functionTo (lib.types.submodule {
              options = {
                nodes = lib.mkOption {type = lib.types.attrsOf lib.types.deferredModule;};
                testScript = lib.mkOption {type = lib.types.either lib.types.lines (lib.types.functionTo lib.types.lines);};
              };
            });
          };
        };
      });
    };
    config = {
      packages = lib.mkMerge (map (x: x.packages) builds);
      deferredChecks = lib.mkMerge (map (x: x.deferredChecks) builds);
      checks.workload-images =
        assert lib.all (name: config.packages ? ${name}) (lib.attrNames artifacts);
        assert lib.all (entry:
          config.packages ? ${entry.image}
          && config.packages ? ${entry.guest}
          && config.deferredChecks ? ${entry.check})
        entries;
          pkgs.runCommand "workload-images" {
            passthru = {
              inherit artifacts imagePaths;
              workloads = entries;
            };
            nativeBuildInputs = [pkgs.just pkgs.nix pkgs.jq];
          } ''
            export HOME="$TMPDIR/home" NIX_STATE_DIR="$TMPDIR/nix-state"
            export NIX_CONFIG="experimental-features = nix-command flakes
            store = $TMPDIR/store"
            mkdir -p "$HOME" modules/ops/kernel
            cp ${../../justfile} justfile
            cp ${../ops/kernel/justfile} modules/ops/kernel/justfile
            cp -r ${../ops/cli} modules/ops/cli
            # Expose the evaluated release plan to the real recipe without
            # fetching inputs or building guests inside this sandbox.
            cat > workloads.json <<'EOF'
            ${builtins.toJSON config.checks.workload-images.workloads}
            EOF
            cat > flake.nix <<'EOF'
            {
              outputs = _: {
                checks.x86_64-linux.workload-images.workloads = builtins.fromJSON (builtins.readFile ./workloads.json);
                packages.x86_64-linux.neko7-unrelated-image = {};
              };
            }
            EOF
            just compute images > names
            diff -u ${pkgs.writeText "declared-workloads" (lib.concatMapStrings (name: name + "\n") (lib.attrNames config.workloads))} names
            touch "$out"
          '';
    };
  };
}
