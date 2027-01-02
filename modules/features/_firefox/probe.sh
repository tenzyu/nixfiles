#!/bin/sh
set -eu
test "$1" = -profile
test "$2" = "$MOZ_APP_DATA/default"
test "$3" = --private-window
test "$4" = 'https://fixture.invalid/a b'
test -w "$2"
test "$(stat -c %a "$MOZ_APP_DATA")" = 700
grep -Fx 'Path=default' "$MOZ_APP_DATA/profiles.ini"
jq -e '.firstRunDone and .theme.title == "Catppuccin mocha mauve"' \
    "$2/browser-extension-data/FirefoxColor@mozilla.com/storage.js"
printf '%s\n' "$2" > "$result"
