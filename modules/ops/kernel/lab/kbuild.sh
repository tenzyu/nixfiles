set -euo pipefail
kernel_dir=$(dirname -- "${BASH_SOURCE[0]}")/..
export CCACHE_MAXSIZE=5G CCACHE_COMPILERCHECK=content
if [[ $target == bench ]]; then
    mkdir -p "$base"
    work=$(mktemp -d "$base/bench.XXXXXXXX")
    export CCACHE_DIR="$work/prepare-cache"
    trap 'rm -rf -- "$work"' EXIT
else
    work="$base/daily"
    export CCACHE_DIR="$base/ccache"
    mkdir -p "$work"
    exec 9>"$work/lock"
    flock -n 9 || { echo "Busy: $work" >&2; exit 1; }
fi
mkdir -p "$work/obj"
if [[ $target != bench && -n ${seed:-} ]]; then
    decoded=$(mktemp -d "$work/seed.XXXXXXXX")
    trap 'rm -rf -- "$decoded"' EXIT
    python3 "$kernel_dir"/seed.py unpack "$seed" "$decoded"
    export CCACHE_REMOTE_STORAGE="file://$decoded|read-only"
fi
install -m 600 "$config" "$work/obj/.config"
make_kernel() {
    make -s -C "$src" O="$work/obj" -j"$KERNEL_CORES" CC="ccache gcc" "$@"
}
make_kernel olddefconfig
make_kernel prepare
case $target in
    sched) make_kernel kernel/sched/; exit ;;
    full) make_kernel bzImage modules; exit ;;
    bench) ;;
    *) echo 'Use sched, full or bench' >&2; exit 2 ;;
esac
targets=(kernel/sched/alt_core.o mm/{page_alloc,mmap,mprotect,memfd}.o)
previous="$work/missing"
for pass in cold warm next; do
    export CCACHE_DIR="$work/$pass"
    source "$kernel_dir"/generation.sh "$work/$pass-objects" "$previous" python3 "$kernel_dir"/seed.py
    for target in "${targets[@]}"; do rm -f "$work/obj/$target"; done
    export CCACHE_STATSLOG="$work/$pass.log"
    : > "$CCACHE_STATSLOG"
    echo "$pass"
    time make_kernel "${targets[@]}"
    ccache --show-log-stats
    if [[ $pass != cold ]]; then
        ccache --print-stats | awk '$1 == "remote_storage_hit" && $2 > 0 { hit = 1 } END { exit !hit }'
    fi
    previous="$work/$pass-packed"
    python3 "$kernel_dir"/seed.py pack "$work/$pass-objects" "$previous"
    sha256sum "${targets[@]/#/$work/obj/}" > "$work/$pass.sha"
done
diff -u "$work/cold.sha" "$work/warm.sha"
diff -u "$work/cold.sha" "$work/next.sha"
