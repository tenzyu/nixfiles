set -euo pipefail
kernel_dir=$(dirname -- "${BASH_SOURCE[0]}")
if (( $# )); then
    case $1 in sched|full|bench) ;; *) echo "Usage: just kernel lab [sched|full|bench]" >&2; exit 2 ;; esac
fi
COMPUTE_HOST=${COMPUTE_HOST:-$(nix eval --raw --no-write-lock-file .#debug.config.local.compute.host)}
[[ $(uname -n) == "$COMPUTE_HOST" ]] || { echo "Run in the matching checkout on $COMPUTE_HOST" >&2; exit 1; }
KERNEL_TARGET=${KERNEL_TARGET:-$(nix eval --raw --no-write-lock-file .#debug.config.local.kernelTarget.host)}
host=".#nixosConfigurations.$KERNEL_TARGET"
kernel="$host.config.boot.kernelPackages.kernel"
KERNEL_CORES=$(nix eval --json -f "$kernel_dir"/_cache.nix cores)
export KERNEL_CORES
build=(nix build --no-link --no-update-lock-file --no-write-lock-file
       --max-jobs 1 --cores "$KERNEL_CORES" --builders '' --print-out-paths)
if [[ $# == 0 ]]; then
    state="${XDG_CACHE_HOME:-$HOME/.cache}/nixfiles/kernel"
    mkdir -p "$state"
    # Only use a realised store output. Never realise an old kernel to obtain a seed.
    previous=$(readlink -e "$state/last-kcache" || true)
    pattern=$(nix eval --raw -f "$kernel_dir"/_cache.nix kcachePattern)
    if [[ $previous =~ $pattern && -d $previous ]] &&
       nix-store --check-validity "$previous"; then
        echo "Requesting local kernel seed: $previous" >&2
        mount=$(nix eval --raw -f "$kernel_dir"/_cache.nix manual)
        build+=(--option extra-sandbox-paths "$mount=$previous")
    fi
    "${build[@]}" "$kernel^out,modules" "$host.config.system.build.initialRamdisk"
    # Register an indirect GC root only after kernel and initrd both succeeded.
    seed=$(nix eval --raw --no-write-lock-file "$kernel.kcache.outPath")
    if [[ -d $seed ]] && nix-store --check-validity "$seed"; then
        nix-store --realise "$seed" --add-root "$state/last-kcache" --indirect >/dev/null
    fi
    exit 0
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
export base
exec nix-shell -I nixpkgs="$(nix eval --raw "$host.pkgs.path")" \
    -p gcc gnumake binutils flex bison perl bc openssl elfutils pkg-config ccache python3 util-linux pahole kmod zstd xz zlib \
    --run "bash $(printf %q "$kernel_dir/lab/kbuild.sh")"
