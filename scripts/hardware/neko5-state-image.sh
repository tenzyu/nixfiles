set -euo pipefail
umask 022
mkdir -p seed/{rescue,nix/store,nix/var/nix/db,scratch,home/tenzyu,persist/etc/ssh,persist/var/{log,lib/{nixos,sops-nix,systemd/timers}},persist/root/.ssh}
echo 11111111111111111111111111111111 > seed/persist/etc/machine-id
ssh-keygen -q -t ed25519 -N '' -f seed/persist/etc/ssh/ssh_host_ed25519_key
key=seed/persist/var/lib/sops-nix/key.txt
age-keygen -o "$key"
hash=$(echo trial | mkpasswd -s)
chmod 0700 seed/rescue
echo recovery | mkpasswd -s >seed/rescue/password.hash
chmod 0600 seed/rescue/password.hash
echo "tenzyu-password: $hash" |
  sops encrypt --input-type yaml --output-type yaml --age "$(age-keygen -y "$key")" /dev/stdin > seed/persist/etc/login.yaml
touch seed/scratch/obsolete
truncate -s 6G trial.img
sed 's|^/||' "$1" > paths
tar -c --owner=0 --group=0 -C seed . -C / -T "$PWD/paths" | mkfs.ext4 -q -F -d - trial.img
