# Exercise the production backend with a fresh local cache per generation.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
previous="$work/missing"
echo 'int keep(void) { return 1; }' >keep.c
echo 'int change(void) { return 2; }' >change.c
for pass in cold warm changed; do
    if [[ $pass == changed ]]; then
        echo 'int change(void) { return 3; }' >change.c
    fi
    export CCACHE_DIR="$work/$pass"
    source "$here/generation.sh" "$work/$pass-objects" "$previous" python3 "$here/seed.py"
    for name in keep change; do
        ccache gcc -c "$name.c" -o "$name.o"
        cp "$name.o" "$pass-$name.o"
    done
    previous="$work/$pass-packed"
    python3 "$here/seed.py" pack "$work/$pass-objects" "$previous"
    ccache --print-stats | awk '$1 == "remote_storage_hit" {print $2}' >> hits
done
diff -u <(printf '0\n2\n1\n') hits
cmp cold-keep.o changed-keep.o
cmp cold-change.o warm-change.o
if cmp -s cold-change.o changed-change.o; then exit 1; fi
