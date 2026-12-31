# Run the real terminal flow against command doubles only.
set -euo pipefail
export GC_SCRIPT=$2
export POLICY=$1
export events="$PWD/store-events"
cat > fixture-gc <<'SH'
set -euo pipefail
source "$POLICY"
consistent_generation() {
  if [[ ${CHANGE:-} && -s $events ]]; then echo changed; else echo stable; fi
}
df() { :; }
less() { :; }
nix-store() { [[ $* == '--store daemon --gc --print-dead' ]]; }
sudo() { echo "sudo $*" >> "$events"; }
iets() { echo "iets $*" >> "$events"; }
nh() { echo "nh $*" >> "$events"; }
source "$GC_SCRIPT"
SH
drive() {
  : > "$events"
  status=0
  printf '%s\n' "$2" | script -qec "bash fixture-gc $1" /dev/null || status=$?
  test "$status" = "$3"
}
clean='nh clean all --keep 1 --keep-since 0s --no-gcroots --no-direnv --optimise'
printf '%s\n' "$clean --dry" 'iets cache gc --ttl 0 --dry-run' > expected
if [[ ${3:-} == busy ]]; then
  drive all 'GC ALL' 1
  diff -u expected "$events"
  exit 0
fi
drive gc GC 0
[[ $(cat "$events") == 'sudo -- /run/current-system/sw/bin/nix-store --store daemon --gc' ]]
drive all GC 2
diff -u expected "$events"
CHANGE=1 drive all 'GC ALL' 1
diff -u expected "$events"
drive all 'GC ALL' 0
printf '%s\n' 'iets cache gc --ttl 0' "$clean" >> expected
diff -u expected "$events"
drive unknown GC 2
test ! -s "$events"

# Admission checks never contact the host daemon.
source "$POLICY"
mkdir generation-a generation-b
ln -s "$PWD/generation-a" current
ln -s "$PWD/generation-a" booted
ln -s "$PWD/generation-a" profile
test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
# Each independent mismatch or missing link must fail closed.
for link in current booted profile; do
  ln -sfn "$PWD/generation-b" "$link"
  if consistent_generation current booted profile; then exit 1; fi
  rm "$link"
  if consistent_generation current booted profile; then exit 1; fi
  ln -s "$PWD/generation-a" "$link"
done
test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
