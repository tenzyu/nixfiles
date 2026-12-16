set -euo pipefail
kernel=.#nixosConfigurations.neko5.config.boot.kernelPackages.kernel
[[ $(uname -n) == neko7 ]] || { echo 'Run in the matching checkout on neko7' >&2; exit 1; }
build=(nix build --no-link --no-update-lock-file --no-write-lock-file
       --max-jobs 1 --cores 14 --builders '' --print-out-paths)
if [[ $# == 0 ]]; then
    exec "${build[@]}" "$kernel^out,modules"
fi
src=$("${build[@]}" "$kernel.src")
config=$("${build[@]}" "$kernel.configfile")
export src config target="$1"
if [[ $target == bench ]]; then
    unset seed
elif seed=$(nix build --max-jobs 0 --builders '' --no-link --print-out-paths "$kernel^kcache" 2>/dev/null); then
    export seed
else
    echo "No kernel seed available. Using local ccache." >&2
fi
base="${XDG_CACHE_HOME:-$HOME/.cache}/nixfiles/kernel/${src##*/}"
export work="$base/daily" CCACHE_DIR="$base/ccache"
exec nix-shell -I nixpkgs="$(nix eval --raw .#nixosConfigurations.neko5.pkgs.path)" \
    -p gcc gnumake binutils flex bison perl bc openssl elfutils pkg-config ccache python3 util-linux pahole kmod zstd xz zlib \
    --run 'bash scripts/kernel/kbuild.sh'
