set -euo pipefail
export CCACHE_MAXSIZE=5G
mkdir -p "$work/obj"
exec 9>"$work/lock"
flock -n 9 || { echo "Busy: $work" >&2; exit 1; }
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
for pass in first repeat; do
    for target in "${targets[@]}"; do rm -f "$work/obj/$target"; done
    export CCACHE_STATSLOG="$work/$pass.log"
    : > "$CCACHE_STATSLOG"
    echo "$pass"
    time make_kernel "${targets[@]}"
    ccache --show-log-stats
    sha256sum "${targets[@]/#/$work/obj/}" > "$work/$pass.sha"
done
diff -u "$work/first.sha" "$work/repeat.sha"
