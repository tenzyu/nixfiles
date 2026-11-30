#!/usr/bin/env bash
# First enrollment only. Never format the host block device.
set -Eeuo pipefail
trap 'rc=$?; printf "FAIL: line %s (exit %s): %s\n" "$LINENO" "$rc" "$BASH_COMMAND" >&2; exit "$rc"' ERR
umask 077
[[ $EUID == 0 && $# == 1 && $1 == --allocate-100GiB ]] || {
  echo 'Usage: sudo bash scripts/provision-neko7-mcp-storage.sh --allocate-100GiB' >&2
  exit 2
}
image=/var/lib/neko7-mcp-storage.img
root=/var/lib/neko7-mcp-root
home=/var/lib/neko7-mcp
volume=/var/lib/neko7-mcp-volume
test ! -e "$image" && test ! -L "$image"
for path in "$root" "$home"; do
  test -d "$path" && test ! -L "$path"
  if mountpoint -q "$path"; then
    echo "Refusing existing mount: $path" >&2
    exit 1
  fi
done
if mountpoint -q "$volume"; then
  echo "Refusing existing volume mount" >&2
  exit 1
fi
available=$(df -B1 --output=avail /var/lib | tail -n1)
(( available >= 150 * 1024 * 1024 * 1024 ))
test "$(id -u neko7-mcp)" = 29871
for unit in neko7-mcp-tunnel neko7-mcp neko7-mcp-seed; do
  state=$(systemctl show -p ActiveState --value "$unit")
  [[ $state == inactive || $state == failed ]] || {
    echo "Stop $unit before migration (state $state)." >&2
    exit 1
  }
done
if pgrep -u 29871 >/dev/null; then
  echo 'Execution UID still has running processes' >&2
  exit 1
fi
tmp=$(mktemp /var/lib/.neko7-mcp-storage.XXXXXX)
stage=$(mktemp -d /var/lib/.neko7-mcp-mount.XXXXXX)
cleanup() {
  if mountpoint -q "$stage"; then
    umount "$stage" || {
      echo "Unmount $stage manually; retaining temporary image $tmp" >&2
      return 1
    }
  fi
  rmdir "$stage"
  rm -f -- "$tmp"
}
trap cleanup EXIT
echo "Preparing 100 GiB image..."
fallocate -l 100G "$tmp"
mkfs.ext4 -q -F -m 0 -E nodiscard -L neko7-mcp "$tmp"
mount -o loop,nosuid,nodev "$tmp" "$stage"
mkdir "$stage/root" "$stage/home"
for pair in root home; do
  src=$root
  [[ $pair == home ]] && src=$home
  echo "Copying $src..."
  rsync -aHAXx --numeric-ids "$src/" "$stage/$pair/"
  delta=$(rsync -aHAXxnci --numeric-ids --delete "$src/" "$stage/$pair/")
  [[ -z $delta ]] || { printf '%s\n' "$delta" >&2; exit 1; }
done
test -d "$stage/root/nix/store"
test "$(stat -c %u "$stage/home")" = 29871
test "$(stat -c %a "$stage/home")" = 700
sync -f "$stage"
umount "$stage"
echo "Verifying image allocation..."
# Reallocate any holes introduced during image formatting or use.
fallocate -l 100G "$tmp"
stat -c "Image: %s bytes, %b allocated 512-byte blocks" "$tmp"
(( $(stat -c %b "$tmp") * 512 >= 100 * 1024 * 1024 * 1024 ))
ln "$tmp" "$image"
echo "PASS: 100 GiB MCP volume prepared; original data retained"
echo 'Activate the reviewed NixOS configuration before restarting MCP.'
