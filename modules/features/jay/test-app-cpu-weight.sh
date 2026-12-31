set -euo pipefail
script=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export TEST_DIR="$tmp"
mkdir "$tmp/bin"
printf '#!%s\n' "$(command -v bash)" > "$tmp/bin/systemctl"
cat >> "$tmp/bin/systemctl" <<'MOCK'
set -euo pipefail
[[ $1 == --user ]]
shift
case "$1" in
  list-units)
    printf '%s\n' 'app-jay-firefox-test.scope loaded active running Firefox' 'app-other-test.scope loaded active running Other' 'session-test.scope loaded active running Session'
    ;;
  show)
    case "$2:$4" in
      --property=Slice:app-jay-firefox-test.scope) printf 'app.slice\n' ;;
      --property=Slice:app-other-test.scope) printf 'session.slice\n' ;;
      --property=CPUWeight:app-jay-firefox-test.scope) printf '100\n' ;;
      --property=ActiveState:app-jay-firefox-test.scope)
        if [[ $TEST_CASE == stale ]]; then printf 'inactive\n'; else printf 'active\n'; fi ;;
      *) exit 1 ;;
    esac ;;
  set-property)
    printf '%s\n' "$*" > "$TEST_DIR/write"
    ;;
  *) exit 1 ;;
esac
MOCK
printf '#!%s\n' "$(command -v bash)" > "$tmp/bin/rofi"
cat >> "$tmp/bin/rofi" <<'MOCK'
set -euo pipefail
if [[ $1 == -e ]]; then exit 0; fi
input=$(cat)
case "${*: -1}" in
  'Application scope')
    [[ $input == app-jay-firefox-test.scope ]]
    case "$TEST_CASE" in
      cancel) exit 1 ;;
      foreign) printf 'app-other-test.scope\n' ;;
      *) printf 'app-jay-firefox-test.scope\n' ;;
    esac ;;
  'CPUWeight: 100')
    [[ $input == $'Background (25)\nNormal (100)\nPriority (400)' ]]
    case "$TEST_CASE" in
      reset) printf 'Normal (100)\n' ;;
      priority) printf 'Priority (400)\n' ;;
      *) printf 'Background (25)\n' ;;
    esac ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
for testcase in apply reset priority cancel foreign stale; do
  export TEST_CASE="$testcase"
  rm -f "$tmp/write"
  status=0
  bash -euo pipefail -c 'scope_slice=app.slice; source "$1"' _ "$script" || status=$?
  case "$testcase" in
    apply) [[ $status == 0 && $(cat "$tmp/write") == 'set-property --runtime app-jay-firefox-test.scope CPUWeight=25' ]] ;;
    reset) [[ $status == 0 && $(cat "$tmp/write") == 'set-property --runtime app-jay-firefox-test.scope CPUWeight=100' ]] ;;
    priority) [[ $status == 0 && $(cat "$tmp/write") == 'set-property --runtime app-jay-firefox-test.scope CPUWeight=400' ]] ;;
    cancel) [[ $status == 0 && ! -e $tmp/write ]] ;;
    foreign|stale) [[ $status != 0 && ! -e $tmp/write ]] ;;
  esac
done
printf 'app-cpu-weight: six cases passed\n'
