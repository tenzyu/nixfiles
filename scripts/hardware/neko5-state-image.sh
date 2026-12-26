set -euo pipefail
umask 022
mkdir -p seed/{rescue,nix/store,nix/var/nix/db,home/tenzyu,persist/home/tenzyu,persist/etc/ssh,persist/var/{log,lib/{nixos,sops-nix,systemd/timers}},persist/unused}
echo 11111111111111111111111111111111 > seed/persist/etc/machine-id
ssh-keygen -q -t ed25519 -N '' -f seed/persist/etc/ssh/ssh_host_ed25519_key
key=seed/persist/var/lib/sops-nix/key.txt
age-keygen -o "$key"
hash=$(echo login | mkpasswd -s)
chmod 0700 seed/rescue
echo recovery | mkpasswd -s >seed/rescue/password.hash
chmod 0600 seed/rescue/password.hash
echo "tenzyu-password: $hash" |
  sops encrypt --input-type yaml --output-type yaml --age "$(age-keygen -y "$key")" /dev/stdin > seed/persist/etc/login.yaml
touch seed/provision
mkdir -p seed/persist/home/tenzyu/.nixfiles
echo staged >seed/persist/home/tenzyu/.nixfiles/flake.nix
echo original >seed/home/tenzyu/kept
truncate -s 6G state.img
xargs -a "$1" cp -a --parents -t seed
mv seed/nix seed/@nix
mv seed/persist seed/@persist
image() {
    fakeroot mkfs.btrfs -q --rootdir seed --subvol rw:@persist --subvol rw:@nix "$1"
}
image state.img
mv seed/@persist/home/tenzyu/.nixfiles seed/home/tenzyu/
truncate -s 6G unprepared.img
image unprepared.img
