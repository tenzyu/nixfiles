set -euo pipefail
case $1 in
    daily) kernel=.#nixosConfigurations.neko5.config.boot.kernelPackages.kernel ;;
    minimal) kernel=.#neko5-kernel-minimal ;;
    *) echo 'Use daily or minimal' >&2; exit 2 ;;
esac
[[ $(uname -n) == neko7 ]] || { echo 'Run in the matching checkout on neko7' >&2; exit 1; }
build=(nix build --no-link --no-update-lock-file --no-write-lock-file
       --max-jobs 1 --cores 14 --builders '' --print-out-paths)
if [[ $# == 1 ]]; then
    exec "${build[@]}" "$kernel^out,modules"
fi
src=$("${build[@]}" "$kernel.src")
config=$("${build[@]}" "$kernel.configfile")
export src config target="$2"
base="${XDG_CACHE_HOME:-$HOME/.cache}/nixfiles/kernel/${src##*/}"
export work="$base/$1" CCACHE_DIR="$base/ccache"
exec nix-shell -I nixpkgs="$(nix eval --raw .#nixosConfigurations.neko5.pkgs.path)" \
    -p gcc gnumake binutils flex bison perl bc openssl elfutils pkg-config ccache python3 util-linux pahole kmod zstd xz zlib \
    --run 'bash scripts/kernel/kbuild.sh'
