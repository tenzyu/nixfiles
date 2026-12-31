#!/usr/bin/env bash
set -eu
umask 077
exec python3 "${BASH_SOURCE[0]%/*}/apply-files.py" "$@"
