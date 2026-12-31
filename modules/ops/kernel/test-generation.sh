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

PYTHONPATH="$here" python3 -B "$here/lab/seed-report.py" "$work/cold-packed" "$previous" > report
grep -q '"shared_results": 1,' report
grep -q '"new_results": 1,' report

# A read-only remote hit must survive re-export from a fresh local cache.
python3 "$here/seed.py" promote "$work/cold-packed" "$work/shared"
export CCACHE_DIR="$work/private"
kernelShared="$work/shared"
source "$here/generation.sh" "$work/unused" "$work/cold-packed" python3 "$here/seed.py"
test ! -e "$work/unused"
ccache gcc -c keep.c -o keep.o
cmp keep.o cold-keep.o
ccache --print-stats | grep -Eq '^remote_storage_hit[[:space:]]+1$'
python3 "$here/seed.py" export "$CCACHE_DIR" "$work/exported" "$work/shared" "$work/cold-packed" | grep -Eq 'reused=[1-9]'
python3 "$here/seed.py" unpack "$work/exported" "$work/check"

# Parallel readers have independent writable caches. A changed include must
# invalidate the dependent object even when the source file is unchanged.
echo '#include "value.h"' >dependent.c
echo 'int value(void) { return VALUE; }' >>dependent.c
echo '#define VALUE 42' >value.h
export CCACHE_DIR="$work/header-local" CCACHE_REMOTE_STORAGE="file://$work/header-raw"
ccache gcc -g -MD -c dependent.c -o dependent.o
python3 "$here/seed.py" pack "$work/header-raw" "$work/header-wire"
python3 "$here/seed.py" promote "$work/header-wire" "$work/shared"
export CCACHE_REMOTE_STORAGE="file://$work/shared/raw|read-only"
for reader in one two; do
    (
        export CCACHE_DIR="$work/$reader"
        ccache gcc -c keep.c -o "$reader.o"
        cmp keep.o "$reader.o"
        ccache --print-stats | grep -Eq '^remote_storage_hit[[:space:]]+1$'
    ) &
    readers+=("$!")
done
for pid in "${readers[@]}"; do wait "$pid"; done
cp dependent.o original.o
echo '#define VALUE 127' >value.h
export CCACHE_DIR="$work/new-header"
ccache gcc -g -MD -c dependent.c -o dependent.o
ccache --print-stats | grep -Eq '^cache_miss[[:space:]]+1$'
grep -q value.h dependent.d
if cmp -s original.o dependent.o; then exit 1; fi
cp dependent.o changed.o
gcc -g -MD -c dependent.c -o dependent.o
cmp changed.o dependent.o

# A measured miss and a manifest whose object is absent are different facts.
export CCACHE_DIR="$work/replay" CCACHE_LOGFILE="$work/ccache.log"
ln -s shared snapshot
ccache gcc -c keep.c -o keep.o
ccache gcc -g -MD -c dependent.c -o dependent.o
unset CCACHE_LOGFILE
ccache --print-stats > counters
PYTHONPATH="$here/lab" python3 -B - <<'PYTHON'
from pathlib import Path
import shutil
from warm import summarize, check_modules

cc = shutil.which("ccache")
data = summarize(Path.cwd(), cc)
assert data["remote_hits"] == 1 and data["misses"] == 1, data
assert data["miss_classes"] == {"different_result_for_manifest": 1}, data
assert data["hit_percent"] == 50
for name in ("actual", "expected"):
    path = Path(name, "public/lib/modules/1/kernel/sample.ko.zst")
    path.parent.mkdir(parents=True)
    path.write_bytes(b"same")
assert check_modules(Path("actual"), Path("expected")) == 1
path.write_bytes(b"diff")
try:
    check_modules(Path("actual"), Path("expected"))
except ValueError:
    pass
else:
    raise AssertionError("module mismatch accepted")
PYTHON
