{
  lib,
  options,
  inputs,
  self,
  ...
}: let
  domain = (import ./feature-inventory.nix {inherit lib;}) {
    flake = self;
    hostDefinitions = options.configurations.nixos.definitionsWithLocations;
    homeDefinitions = options.configurations.homeManager.definitionsWithLocations;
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
    && (origin.locations or []) != [];
  hasOrigins = scope: lib.any (row: row.scope == scope && navigable row) domain.features;
in {
  imports = [./instance-recipes.nix];
  flake.featureInventory = domain;
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    graphPython = inputs.nixpkgs-stable.legacyPackages.${system}.python3.withPackages (ps: [
      ps.tree-sitter
      ps.tree-sitter-grammars.tree-sitter-nix
    ]);
    browser = pkgs.writeShellApplication {
      name = "nixfiles-feature-browser";
      runtimeInputs = [pkgs.jq pkgs.fzf pkgs.ripgrep pkgs.bat pkgs.gitMinimal pkgs.coreutils];
      text = builtins.readFile ./feature-browser.sh;
    };
    gc = pkgs.writeShellApplication {
      name = "nixfiles-store-gc";
      runtimeInputs = [pkgs.coreutils pkgs.less pkgs.util-linux];
      text = builtins.readFile ./store-policy.sh + "\n" + builtins.readFile ./store-gc.sh;
    };
    lifecycleFixture = host: version:
      pkgs.writeTextFile {
        name = "nixos-system-${host}-${version}";
        destination = "/bin/switch-to-configuration";
        executable = true;
        text = "#!${pkgs.runtimeShell}\nexit 99\n";
      };
  in
    lib.mkIf (system == "x86_64-linux") {
      packages = {
        feature-graph = pkgs.buildEnv {
          name = "nixfiles-feature-graph";
          paths = [graphPython config.packages.graphify];
          pathsToLink = ["/bin"];
        };
        feature-browser = browser;
        store-gc = gc;
      };
      patchedChecks.operator-interface = assert lib.assertMsg (hasOrigins "system" && hasOrigins "home")
      "Feature inventory has no navigable system or managed home selection";
        pkgs.runCommand "operator-interface" {nativeBuildInputs = [pkgs.nix pkgs.just pkgs.bash pkgs.coreutils pkgs.gitMinimal pkgs.jq pkgs.diffutils pkgs.gawk pkgs.gnused pkgs.util-linux (pkgs.python3.withPackages (ps: [ps.pyte])) config.packages.operator-rom];} ''
          export XDG_STATE_HOME="$TMPDIR/operator-state"
          test -x ${browser}/bin/nixfiles-feature-browser
          status=0
          ${gc}/bin/nixfiles-store-gc </dev/null || status=$?
          test "$status" = 2

          bash ${./test-retain-neko5.sh} ${./retain-neko5.sh}
          bash ${./test-feature-browser.sh} ${./feature-browser.sh}
          bash ${./.}/test-remote-realise.sh ${./.}/remote-realise.sh ${lifecycleFixture "neko5" "26.11"} ${../../justfile} ${../../scripts/kernel/justfile}
          bash ${./.}/test-os.sh ${./.}/os.sh ${lifecycleFixture "fixture" "26.11"} ${lifecycleFixture "fixture" "26.12"}
          bash ${./.}/test-phase.sh ${./.}/phase.sh
          python3 ${./.}/test-progress.py

          # Admission checks never contact the host daemon.
          source ${./store-policy.sh}
          mkdir generation-a generation-b
          ln -s "$PWD/generation-a" current
          ln -s "$PWD/generation-a" booted
          ln -s "$PWD/generation-a" profile
          test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
          # Each independent mismatch or missing link must fail closed.
          for link in current booted profile; do
            ln -sfn "$PWD/generation-b" "$link"
            if consistent_generation current booted profile; then exit 1; fi
            rm "$link"
            if consistent_generation current booted profile; then exit 1; fi
            ln -s "$PWD/generation-a" "$link"
          done
          test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
          touch "$out"
        '';
    };
}
