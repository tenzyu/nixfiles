# Exercise real GC against a disposable store, including a shared dependency.
set -euo pipefail
scratch=$(mktemp -d)
trap 'rm -r -- "$scratch"' EXIT
export NIX_REMOTE="$scratch/store"
root=$scratch/last-system
retain() {
  SSH_ORIGINAL_COMMAND="nixfiles-retain-neko5-v1 $1" bash "$script" "$root"
}
script=$1
make_system() {
  nix-instantiate --eval --strict --json --read-write-mode --argstr revision "$1" -E '
    {revision}: builtins.toFile "nixos-system-neko5-test" (revision + builtins.toFile "dependency" "unchanged")
  ' | jq -er .
}
first=$(make_system first)
dep=$(nix-store -q --references "$first")
test -n "$dep"
retain "$first"
for bad in "$first; id" "$first.drv" "$first/extra" "$dep" "$first-missing"; do
  if retain "$bad"; then exit 1; fi
done
test "$(readlink "$root")" = "$first"
nix-store --gc
nix-store --check-validity "$first"
nix-store --check-validity "$dep"
second=$(make_system second)
retain "$second"
nix-store --gc
nix-store --check-validity "$second" "$dep"
if nix-store --check-validity "$first"; then exit 1; fi
