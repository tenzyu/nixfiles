#!/usr/bin/env bash
set -euo pipefail

nixpkgs_lib=$1
composition_file=$2
fixture=$3

reject() {
  local attribute=$1 diagnostic=$2 output
  if output=$(nix-instantiate --eval --strict --show-trace --arg lib "import $nixpkgs_lib" --arg composition "import $composition_file { lib = import $nixpkgs_lib; }" "$fixture" -A "$attribute" 2>&1); then
    printf 'Unexpected success: %s\n' "$attribute" >&2
    return 1
  fi
  printf '%s\n' "$output" | grep -F -- "$diagnostic" >/dev/null || {
    printf '%s\n' "$output" >&2
    return 1
  }
}

reject pipeline "in named pipeline 'projection-fixture', stage 'reject'"
reject collision "key (first versus second)"
reject typo "cannot replace absent keys: naem"
