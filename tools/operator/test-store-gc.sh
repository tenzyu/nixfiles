# Run the real terminal flow against command doubles only.
set -euo pipefail
export GC_SCRIPT=$1
export events="$PWD/store-events"
cat > fixture-gc <<'SH'
set -euo pipefail
consistent_generation() {
  if [[ ${CHANGE:-} && -s $events ]]; then echo changed; else echo stable; fi
}
lock_system_profile() { flock -n 9; }
exec 9<.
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
drive gc GC 0
grep -Fx 'sudo -- /run/current-system/sw/bin/nix-store --store daemon --gc' "$events"
drive all GC 2
clean='nh clean all --keep 1 --keep-since 0s --no-gcroots --no-direnv --optimise'
printf '%s\n' "$clean --dry" 'iets cache gc --ttl 0 --dry-run' > expected
diff -u expected "$events"
exec {held}<.
flock -n "$held"
drive all 'GC ALL' 1
diff -u expected "$events"
exec {held}<&-
CHANGE=1 drive all 'GC ALL' 1
diff -u expected "$events"
drive all 'GC ALL' 0
printf '%s\n' 'iets cache gc --ttl 0' "$clean" >> expected
diff -u expected "$events"
drive unknown GC 2
test ! -s "$events"
