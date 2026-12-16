set -euo pipefail
export CCACHE_MAXSIZE=5G
mkdir -p "$work/obj"
exec 9>"$work/lock"
flock -n 9 || { echo "Busy: $work" >&2; exit 1; }
if [[ $target != bench && -n ${seed:-} ]]; then
    decoded=$(mktemp -d "$work/seed.XXXXXXXX")
    trap 'rm -rf -- "$decoded"' EXIT
    python3 scripts/kernel/seed.py unpack "$seed" "$decoded"
    export CCACHE_REMOTE_STORAGE="file://$decoded|read-only"
fi
install -m 600 "$config" "$work/obj/.config"
make_kernel() {
    make -s -C "$src" O="$work/obj" -j14 CC="ccache gcc" "$@"
}
make_kernel olddefconfig
make_kernel prepare
case $target in
    sched) make_kernel kernel/sched/; exit ;;
    full) make_kernel bzImage modules; exit ;;
    bench) ;;
    *) echo 'Use sched or full' >&2; exit 2 ;;
esac
targets=(kernel/sched/alt_core.o mm/{page_alloc,mmap,mprotect,memfd}.o)
bench=$(mktemp -d "$work/bench.XXXXXXXX")
trap 'rm -rf -- "$bench"' EXIT
unset CCACHE_REMOTE_STORAGE
for pass in cold warm; do
    export CCACHE_DIR="$bench/$pass" CCACHE_REMOTE_STORAGE="file://$bench/$pass-objects"
    if [[ $pass == warm ]]; then
        python3 scripts/kernel/seed.py unpack "$bench/packed" "$bench/warm-objects"
    fi
    for target in "${targets[@]}"; do rm -f "$work/obj/$target"; done
    export CCACHE_STATSLOG="$work/$pass.log"
    : > "$CCACHE_STATSLOG"
    echo "$pass"
    time make_kernel "${targets[@]}"
    ccache --show-log-stats
    if [[ $pass == cold ]]; then
        python3 scripts/kernel/seed.py pack "$bench/cold-objects" "$bench/packed"
    else
        ccache --print-stats | awk '$1 == "remote_storage_hit" && $2 > 0 { hit = 1 } END { exit !hit }'
    fi
    sha256sum "${targets[@]/#/$work/obj/}" > "$work/$pass.sha"
done
diff -u "$work/cold.sha" "$work/warm.sha"
