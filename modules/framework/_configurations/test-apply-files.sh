#!/usr/bin/env bash
set -euo pipefail

apply=$1
legacy=${2:-/nix/store/00000000000000000000000000000000-home-manager-files}
test -n "$TMPDIR"
test "$HOME" = "$TMPDIR/home"
for directory in "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" \
  "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS" "$XDG_RUNTIME_DIR"; do
  [[ $directory == "$TMPDIR/"* ]]
done
mkdir -p "$TMPDIR/source/nested" "$TMPDIR/outside"
printf 'generation one\n' > "$TMPDIR/first"
printf 'generation two\n' > "$TMPDIR/second"
printf 'recursive\n' > "$TMPDIR/source/nested/with space"
chmod -R a-w "$TMPDIR/source"
ln -s "$legacy/.config/replaced" "$XDG_CONFIG_HOME/replaced"
ln -s "$legacy/.config/retired" "$XDG_CONFIG_HOME/retired"
printf 'keep\n' > "$XDG_CONFIG_HOME/local"
ln -s "$TMPDIR/outside" "$XDG_CONFIG_HOME/foreign-dir"
ln -s "$legacy/.config/another-path" "$XDG_CONFIG_HOME/foreign-link"

generate() {
  jq -n --arg home "$HOME" --arg cfg "$XDG_CONFIG_HOME" --arg tmp "$TMPDIR" \
    --arg generation "$1" --arg extra "${2:-}" '
    {home: $home, stateDirectory: ($home + "/.local/state/nixfiles-profile"),
     units: {}, directories: [$home + "/Documents"],
     files: [
       {path: $cfg + "/replaced", source: $tmp + "/" + $generation, recursive: false}
     ] + (if $generation == "first" then [
       {path: $cfg + "/recursive", source: $tmp + "/source", recursive: true},
       {path: $cfg + "/removed", source: $tmp + "/first", recursive: false},
       {path: $cfg + "/user-replaced", source: $tmp + "/first", recursive: false}
     ] else [] end) + (if $extra == "" then [] else [
       {path: $cfg + "/" + $extra, source: $tmp + "/second", recursive: false}
     ] end)}' > "$TMPDIR/manifest.json"
}

run() {
  python3 "$apply" "$TMPDIR/manifest.json"
}

generate first
run
test -d "$HOME/Documents"
test "$(readlink "$XDG_CONFIG_HOME/replaced")" = "$TMPDIR/first"
test "$(cat "$XDG_CONFIG_HOME/recursive/nested/with space")" = recursive
if test -d "$legacy"; then
  test ! -L "$XDG_CONFIG_HOME/retired"
fi
before=$(stat -c '%i' "$XDG_CONFIG_HOME/replaced")
run
test "$(stat -c '%i' "$XDG_CONFIG_HOME/replaced")" = "$before"

for conflict in local foreign-link foreign-dir foreign-dir/escape recursive; do
  generate second "$conflict"
  if run; then exit 1; fi
  test "$(readlink "$XDG_CONFIG_HOME/replaced")" = "$TMPDIR/first"
  test -L "$XDG_CONFIG_HOME/removed"
  test ! -e "$TMPDIR/outside/escape"
done

rm "$XDG_CONFIG_HOME/user-replaced"
printf 'local change\n' > "$XDG_CONFIG_HOME/user-replaced"
generate second
run
test "$(cat "$XDG_CONFIG_HOME/replaced")" = 'generation two'
test "$(cat "$XDG_CONFIG_HOME/user-replaced")" = 'local change'
test "$(cat "$XDG_CONFIG_HOME/local")" = keep
test ! -L "$XDG_CONFIG_HOME/removed"
test ! -L "$XDG_CONFIG_HOME/recursive/nested/with space"
test -d "$XDG_CONFIG_HOME/recursive/nested"
test -L "$XDG_CONFIG_HOME/foreign-link"
run
