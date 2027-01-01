# Follow the container runbook under the same lifecycle lock as game backup.
set -euo pipefail
[[ $# == 1 && ( $1 == seed || $1 == deploy || $1 == rollback ) ]] || exit 2
[[ $(hostname -s) == neko7 ]] || exit 1

if [[ $1 != rollback ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  nix build --no-update-lock-file --no-write-lock-file --out-link "$tmp/build" .#neko7-minecraft-system
  candidate=$(readlink -e "$tmp/build")
  [[ -x $candidate/init ]]
  change=(--set "$candidate")
else
  change=(--rollback)
fi
if [[ $1 == seed ]]; then
  sudo bash -euo pipefail -s -- "$candidate" <<'SEED'
profile=/nix/var/nix/profiles/per-container/neko7-mc/system
mkdir -p "${profile%/*}"
exec 9<"${profile%/*}"
flock -n -x 9
[[ ! -L $profile && ! -e $profile ]]
[[ $(systemctl show -p ActiveState --value container@neko7-mc.service) == inactive ]]
nix-env --profile "$profile" --set "$1"
[[ $profile -ef $1 ]]
SEED
  exit
fi
game diagnose minecraft
sudo bash -euo pipefail -s -- "${change[@]}" <<'ROOT'
profile=/nix/var/nix/profiles/per-container/neko7-mc/system
lock=/run/nixfiles-game-locks/minecraft.lock
unit=container@neko7-mc.service
dir=${lock%/*}
for parent in / /run "$dir"; do
  metadata=$(stat -Lc '%u:%a' "$parent")
  [[ ${metadata%:*} == 0 ]] && (( (8#${metadata#*:} & 022) == 0 )) || exit 1
done
[[ $(realpath -e -- "$dir") == "$dir" && $(stat -fLc '%T' "$dir") == tmpfs ]]
[[ $(stat -Lc '%U:%G:%a' "$dir") == root:wheel:750 ]]
[[ -f $lock && ! -L $lock && $(stat -Lc '%U:%G:%a:%h' "$lock") == root:wheel:440:1 ]]
exec 9<"$lock"
[[ $lock -ef /proc/self/fd/9 ]]
flock -n -x 9
[[ ! -e $lock.job && ! -L $lock.job ]]
if [[ $1 == --rollback ]]; then
  previous=$(LC_ALL=C nix-env --profile "$profile" --list-generations | awk '/\(current\)/ {print last} {last=$1}')
  [[ $previous =~ ^[0-9]+$ && -x $profile-$previous-link/init ]]
  candidate=$(readlink -e "$profile-$previous-link")
  set -- --switch-generation "$previous"
else
  candidate=$2
fi
# A lost systemctl reply leaves the same admission guard as the backup operator.
job() {
  mkdir -m 0700 "$lock.job"
  systemctl "$1" "$unit"
  rmdir "$lock.job"
}
[[ -L $profile && -x $profile/init ]]
job stop
[[ $(systemctl show -p ActiveState --value "$unit") == inactive ]]
[[ $(systemctl show -p MainPID --value "$unit") == 0 ]]
nix-env --profile "$profile" "$@"
[[ $profile -ef $candidate ]]
job start
active=$(nixos-container run neko7-mc -- readlink -e /run/current-system)
echo "$active"
[[ $active == "$candidate" ]]
ROOT
