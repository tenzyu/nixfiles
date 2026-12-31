set -euo pipefail
here=$(dirname "$(realpath "$0")")
export base=$(mktemp -d)
trap 'rm -rf "$base"' EXIT
cd "$base"
mkdir -p modules/ops
ln -s "$here" modules/ops/kernel
export CCACHE_DIR="$base/ccache"
export src="$base/src" config="$base/config" target=bench KERNEL_CORES=1
mkdir -p "$src" "$base/daily/obj/mm"
echo ok > "$base/daily/obj/mm/mmap.o"
echo cfg > "$config"
cat >"$src/Makefile" <<'MAKE'
Makefile: ;
olddefconfig prepare:
	@echo "$(O)" >> dirs
	@if test "$@" = prepare; then $(CC) -c keep.c -o $(O)/prepare.o; fi
%.o: keep.c
	@mkdir -p $(O)/$(@D)
	$(CC) -c keep.c -o $(O)/$@
MAKE
echo 'int keep(void) { return 1; }' >"$src/keep.c"
exec 9>"$base/daily/lock"
flock -n 9
bash modules/ops/kernel/kbuild.sh >a.log & first=$!
bash modules/ops/kernel/kbuild.sh >b.log & second=$!
wait "$first"
wait "$second"
test "$(sort -u "$src/dirs" | wc -l)" = 2
test "$(cat "$base/daily/obj/mm/mmap.o")" = ok
test -z "$(find "$base" -name 'bench.*')"
test ! -e "$base/ccache" || { echo "bench wrote to the daily cache" >&2; exit 1; }
