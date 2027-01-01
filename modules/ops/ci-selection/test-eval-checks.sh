#!/usr/bin/env bash
set -euo pipefail

script=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"

(
  awk() { return 1; }
  nix() { touch evaluator-called; }
  iets() { touch evaluator-called; }
  export -f awk nix iets
  result=0
  bash "$script" >output 2>err || result=$?
  test "$result" -eq 75
  test ! -s output
  test ! -e evaluator-called
)

awk() { return 0; }
cat >flake.lock <<'EOF'
{"root":"root","nodes":{"root":{"inputs":{"agent-harness":"h"}},"h":{
  "locked":{"type":"git","url":"file:///local/harness","rev":"abc","narHash":"hash"}
}}}
EOF
cp flake.lock original.lock
nix() {
  case "$*" in
    "flake prefetch --json --inputs-from . flake:agent-harness")
      [[ ${remote:-} != yes ]] || return 2
      echo '{"storePath":"/nix/store/00000000000000000000000000000000-source"}' ;;
    *"--no-update-lock-file .#checks.x86_64-linux "*) echo '["framework","sample"]' ;;
    *) return 2 ;;
  esac
}
iets() {
  [[ $IETS_NIX_FALLBACK == never && "$*" == "eval --option allow-import-from-derivation false --json --readonly-mode --workers 1 "* ]] || return 2
  [[ $9 == --reference-lock-file ]] || return 2
  if [[ ${remote:-} == yes ]]; then
    cmp flake.lock "${10}" || return 2
  else
    jq -e '.nodes.h.locked == {type:"path",path:"/nix/store/00000000000000000000000000000000-source",narHash:"hash"}' "${10}" >/dev/null || return 2
  fi
  case "${!#}" in
    *.framework) echo '[{"name":"framework","drvPath":"/nix/store/00000000000000000000000000000000-suite.drv"}]' ;;
    *.remaining) echo "$response"; return "$status" ;;
    *) return 2 ;;
  esac
}
export -f awk nix iets
export status=0 response
row='{"name":"sample","drvPath":"/nix/store/11111111111111111111111111111111-test.drv"}'
response="[$row]"
bash "$script" | jq -e 'keys == ["framework","sample"] and (.sample | endswith("-test.drv"))'
cmp original.lock flake.lock
for response in '[]' "[$row,$row]" "${row}" '[{"name":"extra"}]' \
  '[{"name":"sample","drvPath":"bad.drv"}]' "[${row%\}},\"error\":\"failed\"}]" 'bad JSON'; do
  if bash "$script" >output 2>err; then exit 1; fi
  test ! -s output
done
status=7
response="[$row]"
if bash "$script" >output 2>err; then exit 1; fi
test ! -s output

status=0
jq '.nodes.h.locked.url = "https://example.org/harness"' original.lock >flake.lock
remote=yes bash "$script" | jq -e 'keys == ["framework","sample"]'
