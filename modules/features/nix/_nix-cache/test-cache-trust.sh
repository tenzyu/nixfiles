set -euo pipefail
script=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export work
mkdir "$work/bin"
real_install=$(type -P install)
real_grep=$(type -P grep)
real_bash=$(type -P bash)
export real_install real_grep real_bash
stub() {
  printf '#!%s\n%s\n' "$real_bash" "$2" > "$work/bin/$1"
  chmod +x "$work/bin/$1"
}
stub curl 'exit 0'
stub grep '
if [[ $* == *"/etc/nix/nix.conf" ]]; then exit 0; fi
exec "$real_grep" "$@"'
stub install '
# The fixture runs as an unprivileged Nix builder; production retains -o/-g.
[[ $1 == -d && $2 == -m && $3 == 0755 && $4 == -o && $5 == root && $6 == -g && $7 == root ]]
exec "$real_install" -d -m 0755 "$8"'
stub sudo '
if [[ $1 == -- ]]; then
  shift
  [[ $2 == -s && $3 == -- && $4 == "$work/state/nix.conf" ]] || exit 81
  exec "$@"
fi
[[ $* == "systemctl start selector4nix.service" || $* == "systemctl restart nix-daemon.service" ]]'
export PATH="$work/bin:$PATH"
key=neko7-cache-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
other=neko7-cache-1:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=
pin="$work/state/nix.conf"
run() {
  "$real_bash" -c '
    enrollment="$work/state/nix.conf"
    cache_config="/etc/nix/nixfiles-cache.conf"
    key_name=neko7-cache-1
    server_url=http://cache.invalid:15000/
    proxy_url=http://127.0.0.1:15496/
    root_bash=$real_bash
    lock_command=$(type -P flock)
    script=$1
    shift
    source "$script"
  ' fixture "$script" "$@"
}
run "$key"
grep -Fx "extra-trusted-public-keys = $key" "$pin"
grep -Fx '!include /etc/nix/nixfiles-cache.conf' "$pin"
cp "$pin" "$work/saved"
run "$key"
cmp "$work/saved" "$pin"
if run "$other"; then exit 1; fi
cmp "$work/saved" "$pin"
# Existing enrolled users can explicitly re-enroll the SAME verified key.
printf '%s\n' 'extra-substituters = http://old-proxy/ http://old-server/' "extra-trusted-public-keys = $key" > "$pin"
run "$key"
cmp "$work/saved" "$pin"
mv "$pin" "$pin.disabled"
if run "$other"; then exit 1; fi
test ! -e "$pin"
run "$key"
cmp "$work/saved" "$pin"
cmp "$work/saved" "$pin.disabled"
rm "$pin.disabled"
# Unknown root-managed configuration must not be replaced.
printf '%s\n' 'require-sigs = false' "extra-trusted-public-keys = $key" > "$pin"
cp "$pin" "$work/unknown"
if run "$key"; then exit 1; fi
cmp "$work/unknown" "$pin"
rm "$pin"
# The real directory lock serializes the compare-and-publish transaction.
run "$key" > "$work/a.log" 2>&1 & a=$!
run "$other" > "$work/b.log" 2>&1 & b=$!
success=0
if wait "$a"; then success=$((success + 1)); fi
if wait "$b"; then success=$((success + 1)); fi
test "$success" -eq 1
test "$(wc -l < "$pin")" -eq 2
echo 'Cache pin transaction: identity retention, legacy re-enrollment, refusal and concurrent writers verified.'
