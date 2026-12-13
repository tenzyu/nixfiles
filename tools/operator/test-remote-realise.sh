# Offline boundary test. Never use the real daemon, SSH identity, or sudo.
set -euo pipefail
script=$(realpath "$1")
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
mkdir bin
export FIXTURE="$scratch" PATH="$scratch/bin:$PATH"
export DRV=/nix/store/11111111111111111111111111111111-system.drv
export OUT=/nix/store/22222222222222222222222222222222-system
stub() {
  printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$scratch/bin/$1"
  chmod +x "$scratch/bin/$1"
}
stub grep '
[[ $* == "-vE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60
echo "ssh-ng://nixbuilder@neko7 x86_64-linux /root/.ssh/neko7-nixbuilder 4 1 big-parallel - -"
if [[ ${MULTIPLE:-0} == 1 ]]; then echo "second-machine"; fi
'
stub nix '
case "$1 $2" in
  "derivation show")
    echo plan >> "$FIXTURE/events"
    [[ $* == *"--store daemon --no-update-lock-file --no-write-lock-file"* ]] || exit 61
    if [[ ${NO_OUTPUT:-0} == 1 ]]; then
      printf "{\"derivations\":{\"%s\":{\"outputs\":{}}}}\n" "${DRV##*/}"
    else
      printf "{\"derivations\":{\"%s\":{\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\n" "${DRV##*/}" "${OUT##*/}"
    fi ;;
  "build --store")
    echo root >> "$FIXTURE/events"
    [[ $* == *"--store daemon --offline --out-link"* && $* == *"$OUT"* && -f "$FIXTURE/valid" ]] || exit 62
    ln -sfn "$OUT" result ;;
  *) exit 63 ;;
esac'
stub iets '
case "$1 $2" in
  "plumbing resolve")
    echo resolve >> "$FIXTURE/events"
    printf "{\"roots\":[{\"drv\":\"%s\",\"output\":\"out\"}]}\n" "$DRV" ;;
  "build --builder")
    echo register >> "$FIXTURE/events"
    [[ $* == *"--builder daemon --no-build --log-format bar"* ]] || exit 64 ;;
  *) exit 65 ;;
esac'
stub nix-store '
[[ $1 == --store && $2 == daemon && $3 == --check-validity ]] || exit 66
case "$4" in
  "$DRV") [[ ${MISSING_DRV:-0} == 0 ]] ;;
  "$OUT") [[ -f "$FIXTURE/valid" ]] ;;
  *) exit 67 ;;
esac'
stub readlink '
if [[ $1 == -e && $2 == result && -L result ]]; then
  exec '"$(type -P readlink)"' result
fi
exec '"$(type -P readlink)"' "$@"'
stub sudo '
if [[ $* == "-n -v" ]]; then
  echo auth-check >> "$FIXTURE/events"
  [[ ${AUTH_REQUIRED:-0} == 0 ]]
  exit $?
fi
if [[ $* == -v ]]; then
  echo auth-prompt >> "$FIXTURE/events"
  [[ ${AUTH_FAIL:-0} == 0 ]]
  exit $?
fi
[[ $1 == -n ]] || exit 68
shift
[[ $1 == -- && $2 == env &&
   $3 == "NIX_SSHOPTS=-oBatchMode=yes -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes" &&
   $4 == /run/current-system/sw/bin/nix ]] || exit 68
shift 4
peer="ssh-ng://nixbuilder@neko7?ssh-key=/root/.ssh/neko7-nixbuilder&compress=true&max-connections=4"
case "$1" in
  build)
    if [[ ${5:-} == local ]]; then
      echo import >> "$FIXTURE/events"
      [[ $# == 18 && $2 == --log-format && $3 == bar-with-logs && $4 == --store &&
         $6 == --max-jobs && $7 == 0 && $8 == --option &&
         $9 == builders && -z ${10} && ${11} == --option &&
         ${12} == narinfo-cache-negative-ttl && ${13} == 0 &&
         ${14} == --option && ${15} == extra-substituters &&
         ${16} == "$peer&priority=1000&trusted=true" &&
         ${17} == --no-link && ${18} == "$OUT" ]] || exit 71
      [[ ${FAIL_COPY:-0} == 0 ]] || exit 72
      touch "$FIXTURE/valid"
      exit 0
    fi
    echo remote >> "$FIXTURE/events"
    [[ $# == 10 && $2 == --log-format && $3 == bar-with-logs && $4 == --store && $5 == "$peer" &&
       $6 == --eval-store && $7 == daemon &&
       $8 == --no-link && $9 == --print-out-paths && ${10} == "$DRV^out" ]] || exit 69
    [[ ${FAIL_REMOTE:-0} == 0 ]] || exit 70
    printf "%s\n" "${WRONG_OUT:-$OUT}" ;;
  *) exit 73 ;;
esac'
reset() { rm -f events valid result; }
expect() { printf '%s\n' "$@" > expected; cmp expected events; }
fail() { if bash "$script" "$@" > out; then echo 'unexpected success' >&2; exit 1; fi; }
bash "$script" --plan .#fixture | jq -e --arg drv "$DRV" --arg out "$OUT" '.drv == $drv and .out == $out' >/dev/null
expect plan
reset
bash "$script" .#fixture > out
expect plan auth-check remote auth-check import root
test "$(cat out)" = "$OUT"
rm events
bash "$script" .#fixture > out
expect plan root
reset
bash "$script" --iets .#fixture > out
expect resolve register plan auth-check remote auth-check import root
reset
bash "$script" "$DRV" > out
expect plan auth-check remote auth-check import root
reset
WRONG_OUT=/nix/store/wrong fail .#fixture
expect plan auth-check remote
reset
FAIL_REMOTE=1 fail .#fixture
expect plan auth-check remote
reset
FAIL_COPY=1 fail .#fixture
expect plan auth-check remote auth-check import
reset
AUTH_REQUIRED=1 bash "$script" .#fixture > out
expect plan auth-check auth-prompt remote auth-check auth-prompt import root
reset
AUTH_REQUIRED=1 AUTH_FAIL=1 fail .#fixture
expect plan auth-check auth-prompt
reset
MISSING_DRV=1 fail .#fixture
expect plan
reset
NO_OUTPUT=1 fail .#fixture
expect plan
reset
MULTIPLE=1 fail .#fixture
test ! -e events
touch result
fail .#fixture
test ! -e events
echo 'Remote realisation boundary tests passed.'
