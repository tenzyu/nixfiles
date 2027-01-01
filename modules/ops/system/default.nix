{lib, ...}: {
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    tests = lib.fileset.toSource {
      root = ./.;
      fileset =
        lib.fileset.difference
        (lib.fileset.fileFilter (f: f.hasExt "py" || f.hasExt "sh") ./.)
        (lib.fileset.unions [./test-update.sh ./update.sh ./test-parallel-substitution.sh]);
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
      packages.store-gc = gc;
      checks.operator-recipes =
        pkgs.runCommand "operator-recipes" {
          nativeBuildInputs = [pkgs.just pkgs.jq pkgs.util-linux];
        } ''
          cp ${../../../justfile} justfile
          mkdir -p modules/ops/kernel
          cp ${../kernel/justfile} modules/ops/kernel/justfile
          cp -r ${../cli} modules/ops/cli
          just > default-help
          just --list > all-recipes
          diff -u all-recipes default-help
          just --dry-run lock update
          just --dry-run lock update nixpkgs wrappers
          bash ${./test-update.sh} ${./update.sh}
          just --dry-run build
          just --dry-run switch nix
          just --dry-run boot
          just --dry-run plan
          bash modules/ops/cli/test-recipes.sh
          touch "$out"
        '';

      checks.store-gc =
        pkgs.runCommand "store-gc" {
          nativeBuildInputs = [pkgs.util-linux pkgs.gnused];
        } ''
          status=0
          ${gc}/bin/nixfiles-store-gc </dev/null || status=$?
          test "$status" = 2
          mkdir profiles
          sed "s|/nix/var/nix/profiles|$PWD/profiles|" ${./store-policy.sh} > policy
          bash ${./test-store-gc.sh} "$PWD/policy" ${./store-gc.sh}
          touch "$out"
        '';

      patchedChecks.operator-substitution =
        pkgs.runCommand "operator-substitution" {
          nativeBuildInputs = [pkgs.nix pkgs.jq pkgs.python3 config.packages.operator-rom];
        } ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"
          bash ${./test-parallel-substitution.sh} ${pkgs.runCommand "unsigned-fixture" {} "echo fixture > $out"}
          touch "$out"
        '';

      patchedChecks.operator-interface =
        pkgs.runCommand "operator-interface" {nativeBuildInputs = [pkgs.nix pkgs.just pkgs.bash pkgs.coreutils pkgs.jq pkgs.diffutils pkgs.gawk pkgs.gnused pkgs.util-linux (pkgs.python3.withPackages (ps: [ps.pyte])) config.packages.operator-rom];} ''
          export XDG_STATE_HOME="$TMPDIR/operator-state"
          bash ${tests}/test-remote-realise.sh ${tests}/remote-realise.sh ${lifecycleFixture "neko5" "26.11"} ${../../../justfile} ${../kernel/justfile} ${../cli}
          bash ${tests}/test-os.sh ${tests}/os.sh ${lifecycleFixture "fixture" "26.11"} ${lifecycleFixture "fixture" "26.12"}
          bash ${tests}/test-phase.sh ${tests}/phase.sh
          python3 ${tests}/test-progress.py

          touch "$out"
        '';
    };
}
