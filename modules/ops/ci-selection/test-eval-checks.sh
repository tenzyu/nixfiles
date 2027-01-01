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
nix() {
  case "$*" in
    *"--no-update-lock-file .#checks.x86_64-linux "*) echo '["framework","sample"]' ;;
    *) return 2 ;;
  esac
}
iets() {
  [[ $IETS_NIX_FALLBACK == never && "$*" == "eval --option allow-import-from-derivation false --json --readonly-mode --workers 1 "* ]] || return 2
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
for response in '[]' "[$row,$row]" "${row}" '[{"name":"extra"}]' \
  '[{"name":"sample","drvPath":"bad.drv"}]' "[${row%\}},\"error\":\"failed\"}]" 'bad JSON'; do
  if bash "$script" >output 2>err; then exit 1; fi
  test ! -s output
done
status=7
response="[$row]"
if bash "$script" >output 2>err; then exit 1; fi
test ! -s output
