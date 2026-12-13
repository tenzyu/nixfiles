# Offline lifecycle adapter tests. The activation executable is a fixture;
# the real NH, daemon, and sudo are never called.
set -euo pipefail
script=$(realpath "$1")
export OUT=$2
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/repo/tools/operator" "$scratch/bin"
cp "$script" "$scratch/repo/tools/operator/os.sh"
cd "$scratch/repo"
export FIXTURE="$scratch" PATH="$scratch/bin:$PATH"
export TARGET=.#nixosConfigurations.fixture.config.system.build.toplevel
stub() {
  printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$scratch/bin/$1"
  chmod +x "$scratch/bin/$1"
}
stub hostname '[[ $* == -s ]] && echo fixture'
stub grep '
[[ $* == "-qvE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60
[[ ${REMOTE:-0} == 1 ]]
'
stub iets '
echo iets >> "$FIXTURE/events"
[[ $* == "build --builder daemon --timings --out-link result $TARGET" ]] || exit 61
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 62
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
'
stub nix '
echo nix >> "$FIXTURE/events"
[[ $* == "build --store daemon --no-update-lock-file --no-write-lock-file --print-out-paths --out-link result $TARGET" ]] || exit 63
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 64
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
'
stub nix-store '
echo valid >> "$FIXTURE/events"
[[ $* == "--store daemon --check-validity $OUT" && ${INVALID:-0} == 0 ]]
'
stub nh '
echo "nh $2" >> "$FIXTURE/events"
[[ $# == 3 && $1 == os && ( $2 == switch || $2 == boot ) && $3 == "$OUT" ]]
'
cat > tools/operator/remote-realise.sh <<'REMOTE'
set -euo pipefail
echo "remote $*" >> "$FIXTURE/events"
if [[ $1 == --plan ]]; then
  echo '{"fixture":true}'
  exit 0
fi
[[ $* == "--iets $TARGET" || $* == "$TARGET" ]] || exit 65
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 66
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
REMOTE

run() { bash tools/operator/os.sh "$@"; }
reset() { rm -f "$FIXTURE/events" result; }
expect() {
  printf '%s\n' "$@" > "$FIXTURE/expected"
  cmp "$FIXTURE/expected" "$FIXTURE/events"
}
fail() {
  if run "$@" > "$FIXTURE/stdout"; then
    echo 'unexpected lifecycle success' >&2
    exit 1
  fi
}

test "$(run plan)" = '{"fixture":true}'
expect "remote --plan --iets $TARGET"
reset
run build > "$FIXTURE/stdout"
expect iets valid
test "$(cat "$FIXTURE/stdout")" = "$OUT"
reset
run switch
expect iets valid 'nh switch'
reset
run boot nix
expect nix valid 'nh boot'
reset
REMOTE=1 run build
expect "remote --iets $TARGET" valid
reset
REMOTE=1 run switch
expect "remote --iets $TARGET" valid 'nh switch'
reset
REMOTE=1 run boot nix
expect "remote $TARGET" valid 'nh boot'
reset
ln -s "$OUT" result
FAIL_BUILD=1 fail switch
expect iets
reset
REMOTE=1 FAIL_BUILD=1 fail switch
expect "remote --iets $TARGET"
reset
WRONG_OUT=/nix/store/wrong fail switch
expect iets
reset
INVALID=1 fail switch
expect iets valid
reset
touch result
fail boot
test ! -e "$FIXTURE/events"
reset
fail switch unknown
test ! -e "$FIXTURE/events"
fail garbage
test ! -e "$FIXTURE/events"
echo 'NixOS lifecycle adapter tests passed'
