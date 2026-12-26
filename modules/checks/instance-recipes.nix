{...}: {
  perSystem = {
    pkgs,
    workloadPlan,
    ...
  }: {
    checks.instance-recipes =
      pkgs.runCommand "instance-recipes-check" {
        passthru.workloads = workloadPlan;
        nativeBuildInputs = [pkgs.gitMinimal pkgs.gnused pkgs.gnugrep pkgs.just pkgs.bash pkgs.coreutils pkgs.python3 pkgs.nix pkgs.jq pkgs.diffutils];
      } ''
        cp ${../../justfile} justfile
        mkdir -p scripts/kernel
        cp ${../../scripts/kernel}/{justfile,proposal.py,build.sh,warm.sh} scripts/kernel/
        just > default-help
        just --list > all-recipes
        diff -u all-recipes default-help
        just kernel > help
        just --list kernel > recipes
        diff -u recipes help
        just kernel config --help
        just --dry-run kernel build
        just --dry-run kernel verify before.json after.json
        export HOME="$TMPDIR/home" NIX_STATE_DIR="$TMPDIR/nix-state"
        export NIX_CONFIG="experimental-features = nix-command flakes
        store = $TMPDIR/store"
        mkdir -p "$HOME"
        cat > flake.nix <<'EOF'
        {
          outputs = _: {
            checks.x86_64-linux.instance-recipes.workloads = [{name = "family-photos";}];
            packages.x86_64-linux.neko7-unrelated-image = {};
            nixosConfigurations.fixture = {
              config.services.test.enable = true;
              options.services.test.enable.definitionsWithLocations = [{file = "fixture.nix";}];
            };
            featureInventory.features = ["test"];
          };
        }
        EOF
        test "$(just hosts)" = fixture
        test "$(just value fixture services.test.enable)" = true
        test "$(just origins fixture services.test.enable)" = fixture.nix
        test "$(just feature-data | jq -r '.[]')" = test
        just images > names
        diff -u <(echo family-photos) names
        for mode in lab warm; do
          if just kernel "$mode" unknown 2>error; then exit 1; fi
          grep -F "Usage: just kernel $mode" error
        done
        just --dry-run update
        just --dry-run update nixpkgs home-manager
        bash ${../../tools/operator/test-update.sh} ${../../tools/operator/update.sh}
        just --dry-run build
        just --dry-run switch nix
        just --dry-run boot
        just --dry-run plan
        just --dry-run lab fixture
        just --dry-run lab-stop fixture
        mkdir -p lib/operator tools/operator
        cp ${../../lib/operator/inspect-hosts.nix} lib/operator/inspect-hosts.nix
        cp ${../../lib/operator/inspect-feature.nix} lib/operator/inspect-feature.nix
        cp ${../../tools/operator/inspect_config.py} tools/operator/inspect_config.py
        bash ${../../tools/operator/test-inspect-config.sh}
        touch "$out"
      '';
  };
}
