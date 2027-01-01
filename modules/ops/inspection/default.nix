{
  lib,
  options,
  getSystem,
  inputs,
  self,
  ...
}: let
  systemConfig = getSystem "x86_64-linux";
  domain = (import ./_feature-inventory.nix {inherit lib;}) {
    flake = self;
    inherit (systemConfig) checks;
    inherit (systemConfig.allModuleArgs) options;
    # flake is a submodule option; the outer definitions retain the original
    # declaration locations, unlike the synthetic evaluated module wrappers.
    moduleDefinitions = options.flake.definitionsWithLocations;
  };
  navigable = row: let
    sources = row.sources.selection ++ row.sources.registration;
    origin = lib.attrByPath row.originPath {} domain.origins;
  in
    row.enabled
    && row.sources.selection != []
    && row.sources.registration != []
    && lib.all (path: builtins.pathExists (self.outPath + "/" + path)) sources
    && lib.any (path: lib.elem path (origin.files or [])) row.sources.selection;
  hasOrigins = scope: lib.any (row: row.scope == scope && navigable row) domain.features;
in {
  flake.featureInventory = domain;
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    python = inputs.nixpkgs-stable.legacyPackages.${system}.python3;
    inherit (config.packages) graphify;
    tools = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./inspect_config.py ./_inspect-feature.nix ./_inspect-hosts.nix ./feature_graph.py];
    };
    root = ../../..;
    nixSources = lib.fileset.toSource {
      inherit root;
      fileset = lib.fileset.fileFilter (file: file.hasExt "nix") root;
    };
    files = map (path: lib.removePrefix "./" (lib.path.removePrefix root path)) (lib.fileset.toList root);
    localPackageChecks = map (name: "package-${name}") (lib.attrNames (self.overlays.local-packages pkgs pkgs));
    packageChecks = lib.unique (localPackageChecks ++ lib.filter (lib.hasPrefix "package-") (lib.attrNames domain.checkSources));
    forwarded = lib.attrNames config.deferredChecks ++ lib.attrNames config.patchedChecks;
    owners = lib.genAttrs (forwarded ++ packageChecks) (_: []) // domain.checkOwners;
    validOwner = name: paths:
      lib.assertMsg (domain.checkSources ? ${name} && paths != [] && lib.all (path: lib.elem path files) paths)
      "Missing registration or owner for ${name}: ${builtins.toJSON paths}";
    validPackageOwner = name: let
      package = config.packages.${lib.removePrefix "package-" name};
      source = lib.removePrefix (toString root + "/") (toString package.passthru.tests.nixfiles.passthru.testSource);
    in
      lib.assertMsg (owners.${name} == [source])
      "Wrong package test owner for ${name}: expected ${source}, found ${builtins.toJSON owners.${name}}";
    browser = pkgs.writeShellApplication {
      name = "nixfiles-feature-browser";
      runtimeInputs = [pkgs.jq pkgs.fzf pkgs.ripgrep pkgs.bat pkgs.gitMinimal pkgs.coreutils];
      text = builtins.readFile ./feature-browser.sh;
    };
  in
    lib.mkIf (system == "x86_64-linux") {
      packages = {
        feature-graph = python.withPackages (ps: [
          # toPythonModule calls overrideAttrs, rebuilding this Python application.
          # Supply only the module metadata consumed by withPackages.
          (graphify
            // {
              pythonModule = python;
              requiredPythonModules = ps.requiredPythonModules graphify.propagatedBuildInputs;
            })
        ]);
        feature-browser = browser;
        inspect-config = pkgs.writeShellApplication {
          name = "inspect-config";
          runtimeInputs = [pkgs.gitMinimal pkgs.nix];
          text = ''
            exec ${config.packages.feature-graph}/bin/python3 -B ${tools}/inspect_config.py "$@"
          '';
        };
      };
      checks.architecture =
        assert lib.all lib.id (lib.mapAttrsToList validOwner owners);
        assert lib.all validPackageOwner packageChecks;
          pkgs.runCommand "architecture" {} ''
            export PYTHONPATH=${lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.unions [./audit_graph.py ./feature_graph.py ./layers.py ./test_architecture.py];
            }}
            ${config.packages.feature-graph}/bin/python3 -B ${./test_layer_policy.py} ${../../../layers.toml}
            ${config.packages.feature-graph}/bin/python3 -B "$PYTHONPATH/test_architecture.py" ${nixSources} ${pkgs.writeText "architecture-files.json" (builtins.toJSON files)} ${../../../layers.toml}
            touch "$out"
          '';
      checks.inspection = assert lib.assertMsg (hasOrigins "system" && hasOrigins "home")
      "Feature inventory has no navigable system or managed home selection";
        pkgs.runCommand "inspection" {
          nativeBuildInputs = [pkgs.gitMinimal pkgs.gnused pkgs.just pkgs.jq pkgs.nix config.packages.feature-graph];
        } ''
          export HOME="$TMPDIR/home" NIX_STATE_DIR="$TMPDIR/nix-state"
          export NIX_CONFIG="experimental-features = nix-command flakes
          store = $TMPDIR/store"
          mkdir -p "$HOME" modules/ops/kernel
          test -x ${browser}/bin/nixfiles-feature-browser
          bash ${./test-feature-browser.sh} ${./feature-browser.sh}
          cp ${../../../justfile} justfile
          cp ${../kernel/justfile} modules/ops/kernel/justfile
          cp -r ${../cli} modules/ops/cli
          export INSPECT_CONFIG=${lib.getExe config.packages.inspect-config}
          bash ${./test-inspect-config.sh}
          touch "$out"
        '';
    };
}
