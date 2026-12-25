{...}: {
  perSystem = {pkgs, ...}: {
    checks.instance-recipes =
      pkgs.runCommand "instance-recipes-check" {
        nativeBuildInputs = [pkgs.just pkgs.bash pkgs.coreutils pkgs.python3 pkgs.diffutils];
      } ''
        cp ${../../justfile} justfile
        mkdir -p scripts/kernel
        cp ${../../scripts/kernel}/{justfile,proposal.py,build.sh,warm.sh} scripts/kernel/
        just kernel > help
        just --list kernel > recipes
        diff -u recipes help
        just kernel config --help
        just --dry-run kernel build
        just --dry-run kernel verify before.json after.json
        for mode in lab warm; do
          if just kernel "$mode" unknown 2>error; then exit 1; fi
          grep -F "Usage: just kernel $mode" error
        done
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
