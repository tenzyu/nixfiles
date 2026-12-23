{...}: {
  perSystem = {pkgs, ...}: {
    checks.instance-recipes =
      pkgs.runCommand "instance-recipes-check" {
        nativeBuildInputs = [pkgs.just pkgs.bash pkgs.coreutils];
      } ''
        cp ${../../justfile} justfile
        just --list > commands
        for cmd in update build switch boot plan images instances status lab lab-stop; do
          grep -E "^[[:space:]]+$cmd([[:space:]]|$)" commands
        done
        for cmd in new backup delete lab-vm; do
          if grep -E "^[[:space:]]+$cmd([[:space:]]|$)" commands; then exit 1; fi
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
        touch "$out"
      '';
  };
}
