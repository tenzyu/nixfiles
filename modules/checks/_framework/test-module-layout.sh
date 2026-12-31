#!/usr/bin/env bash
set -euo pipefail

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/modules/framework/_configurations"
cp "$1" "$scratch/modules/default.nix"
cp "$2" "$scratch/modules/framework/_configurations/hosts.nix"
printf '{}\n' > "$scratch/modules/framework/configurations.nix"
lib=$3
tree=$4
cd "$scratch"
mkdir -p modules/{hosts/{laptop/{system,home,_private},server},features/_mixer,checks,workloads,ops}
cat > discover.nix <<'NIX'
{lib, tree}:
let
  inherit (lib) mkOption types;
  selection.options.selected = mkOption {
    type = types.listOf types.str;
    default = [];
  };
  result = lib.evalModules {
    specialArgs.inputs.import-tree = tree;
    modules = [
      ./modules
      selection
      {
        options.configurations.nixos = mkOption {
          type = types.attrsOf (types.submodule {
            options = {
              module = mkOption {type = types.deferredModule;};
              homeModules = mkOption {type = types.listOf types.deferredModule;};
            };
          });
        };
      }
    ];
  };
  select = modules: (lib.evalModules {modules = [selection] ++ modules;}).config.selected;
in {
  flake = lib.sort builtins.lessThan result.config.selected;
  hosts = lib.mapAttrs (_: host: {
    system = select [host.module];
    home = select host.homeModules;
  }) result.config.configurations.nixos;
}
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
expect() {
  local output
  output=$(discover)
  test "$output" = "$1" || { echo "Unexpected layout: $output" >&2; exit 1; }
}

host=modules/hosts/laptop
echo '{selected = ["laptop"];}' > "$host/configuration.nix"
echo '{selected = ["hardware"];}' > "$host/hardware-configuration.nix"
echo '{selected = ["meta"];}' > "$host/meta.nix"
echo '{selected = ["system-a"];}' > "$host/system/a.nix"
echo '{selected = ["system-z"];}' > "$host/system/z.nix"
echo '{selected = ["home-a"];}' > "$host/home/a.nix"
echo '{selected = ["home-z"];}' > "$host/home/z.nix"
echo '{selected = ["server"];}' > modules/hosts/server/configuration.nix
echo 'throw "private host file"' > "$host/_private.nix"
echo 'throw "private host data"' > "$host/_private/unused.nix"
echo 'throw "private system fragment"' > "$host/system/_helper.nix"
echo 'throw "private user fragment"' > "$host/home/_helper.nix"
ln -s _helper.nix "$host/home/alias.nix"
mkdir "$host/system/directory.nix"
echo 'throw "nested system fragment"' > "$host/system/directory.nix/default.nix"
echo '{selected = ["mixer"];}' > modules/features/mixer.nix
echo 'throw "private helper"' > modules/features/_mixer/helper.nix

hosts='"hosts":{"laptop":{"home":["home-z","home-a"],"system":["system-z","system-a","hardware","laptop"]},"server":{"home":[],"system":["server"]}}'
expect '{"flake":["meta","mixer"],'"$hosts"'}'

mv "$host/configuration.nix" "$host/system/"
reject "hosts/laptop/configuration.nix"
ln -s system/configuration.nix "$host/configuration.nix"
reject "hosts/laptop/configuration.nix"
rm "$host/configuration.nix"
mkdir "$host/configuration.nix"
reject "hosts/laptop/configuration.nix"
rmdir "$host/configuration.nix"
mv "$host/system/configuration.nix" "$host/configuration.nix"
touch "$host/misc.nix"
reject "hosts/laptop/misc.nix"
rm "$host/misc.nix"
mkdir "$host/misc"
reject "hosts/laptop/misc"
rmdir "$host/misc"
ln -s laptop modules/hosts/alias
reject "Expected a host directory at hosts/alias"
rm modules/hosts/alias

mv modules/features/{_mixer,_helpers}
reject "features/_helpers"
echo '{selected = ["helpers"];}' > modules/features/helpers.nix
expect '{"flake":["helpers","meta","mixer"],'"$hosts"'}'
mkdir -p modules/features/bundle/_assets
echo 'throw "private bundle helper"' > modules/features/bundle/_assets/helper.nix
reject "features/bundle/_assets"
echo '{selected = ["bundle"];}' > modules/features/bundle/default.nix
expect '{"flake":["bundle","helpers","meta","mixer"],'"$hosts"'}'
