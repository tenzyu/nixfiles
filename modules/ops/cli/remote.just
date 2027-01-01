set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list remote

# Resolve one installable without building or importing it.
plan installable output="out":
    @bash modules/ops/system/remote-realise.sh --plan "$1" "$2"

# Whole-DAG remote realisation with cache-first runtime import (no activation).
realise installable output="out":
    bash modules/ops/system/remote-realise.sh "$1" "$2"
