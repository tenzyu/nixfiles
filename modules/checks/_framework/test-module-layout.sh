#!/usr/bin/env bash
set -euo pipefail

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/modules"
cp "$1" "$scratch/modules/default.nix"
cd "$scratch"
mkdir -p modules/{hosts/laptop/kernel,features/_mixer,framework,checks,workloads,ops}
lib=$2
tree=$3
cat > discover.nix <<'NIX'
{lib, tree}:
let
  result = lib.evalModules {
    specialArgs.inputs.import-tree = tree;
    modules = [
      ./modules
      {options.selected = lib.mkOption {type = lib.types.listOf lib.types.str;};}
    ];
  };
in lib.sort builtins.lessThan result.config.selected
NIX
discover() {
  nix-instantiate --eval --strict --json discover.nix --arg lib "import $lib" --arg tree "import $tree"
}
reject() {
  local output
  if output=$(discover 2>&1); then
    echo "Unexpected success: $output" >&2
    exit 1
  fi
  grep -Fq -- "$1" <<< "$output" || { echo "$output" >&2; exit 1; }
}

host=modules/hosts/laptop
echo '{selected = ["laptop"];}' > "$host/configuration.nix"
echo 'throw "unselected host fragment"' > "$host/kernel/unused.nix"
echo '{selected = ["mixer"];}' > modules/features/mixer.nix
echo 'throw "private helper"' > modules/features/_mixer/helper.nix
test "$(discover)" = '["laptop","mixer"]'

mv "$host/configuration.nix" "$host/kernel/"
reject "hosts/laptop/configuration.nix"
ln -s kernel/configuration.nix "$host/configuration.nix"
reject "hosts/laptop/configuration.nix"
rm "$host/configuration.nix"
mkdir "$host/configuration.nix"
reject "hosts/laptop/configuration.nix"
rmdir "$host/configuration.nix"
mv "$host/kernel/configuration.nix" "$host/configuration.nix"
touch "$host/misc.nix"
reject "hosts/laptop/misc.nix"
rm "$host/misc.nix"
mv modules/features/{_mixer,_helpers}
reject "features/_helpers"
echo '{selected = ["helpers"];}' > modules/features/helpers.nix
test "$(discover)" = '["helpers","laptop","mixer"]'
mkdir -p modules/features/bundle/_assets
echo 'throw "private bundle helper"' > modules/features/bundle/_assets/helper.nix
reject "features/bundle/_assets"
echo '{selected = ["bundle"];}' > modules/features/bundle/default.nix
test "$(discover)" = '["bundle","helpers","laptop","mixer"]'
