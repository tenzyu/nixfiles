#!/usr/bin/env bash
set -euo pipefail

(
  awk() { return 1; }
  nix() { touch evaluator-called; }
  iets() { touch evaluator-called; }
  export -f awk nix iets
  result=0
  bash "$1" >output 2>err || result=$?
  test "$result" -eq 75
  test ! -s output
  test ! -e evaluator-called
)

awk() { return 0; }
nix() { echo '["framework","sample"]'; }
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
bash "$1" | jq -e 'keys == ["framework","sample"] and (.sample | endswith("-test.drv"))'
for response in '[]' "[$row,$row]" "${row}" '[{"name":"extra"}]' \
  '[{"name":"sample","drvPath":"bad.drv"}]' "[${row%\}},\"error\":\"failed\"}]" 'bad JSON'; do
  if bash "$1" >output 2>err; then exit 1; fi
  test ! -s output
done
status=7
response="[$row]"
if bash "$1" >output 2>err; then exit 1; fi
test ! -s output
