# Independent user profiles. Never restart the session driving the release.
set -euo pipefail
die() { echo "$*" >&2; exit 1; }

[[ $# == 2 ]] || exit 2
case "$1" in
  t3) name=t3-runtime; unit=t3code-neko7.service ;;
  splitcast) name=splitcast-production; unit=splitcast-production.service ;;
  *) exit 2 ;;
esac
case "$2" in
  seed|update|rollback|generations) ;;
  start|stop) [[ $1 == splitcast ]] || exit 2 ;;
  *) exit 2 ;;
esac
[[ $(hostname -s) == neko7 && $(id -un) == tenzyu ]] || die 'Run as tenzyu on neko7.'
profiles=${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles
profile=$profiles/$name
[[ $profiles == /* ]] || die 'An absolute state directory is required.'
if [[ $2 == generations ]]; then
  exec nix-env --profile "$profile" --list-generations
fi

if [[ $2 == seed ]]; then
  mkdir -p "$profiles"
else
  [[ -L $profile && -e $profile ]] || die "Missing profile: $profile. Inspect before seeding."
fi
exec 9<"$profiles"
flock -n 9 || die 'Another release is in progress.'
if [[ $2 == seed ]]; then
  [[ ! -L $profile && ! -e $profile ]] || die "Profile already exists: $profile"
  for link in "$profile"-*-link; do
    [[ ! -L $link && ! -e $link ]] || die "Orphan generation: $link"
  done
fi

if [[ $2 == start || $2 == stop ]]; then
  loaded=$(systemctl --user show "$unit" -p FragmentPath --value)
  [[ $loaded -ef $profile/share/systemd/user/$unit ]] || die "Unexpected unit for $profile."
  systemctl --user "$2" "$unit"
  if [[ $2 == start ]]; then
    systemctl --user is-active --quiet "$unit"
  fi
  exit 0
fi

if [[ $2 == rollback ]]; then
  previous=$(LC_ALL=C nix-env --profile "$profile" --list-generations | awk '/\(current\)/ {print last} {last=$1}')
  [[ $previous =~ ^[0-9]+$ ]] || die 'No previous generation. Inspect the profile before stopping.'
  candidate=$(readlink -e "$profile-$previous-link")
  change=(--switch-generation "$previous")
else
  # Keep the candidate rooted through the hand-off to nix-env.
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  nix build --no-update-lock-file --no-write-lock-file --out-link "$tmp/build" ".#neko7-$1-runtime"
  candidate=$(readlink -e "$tmp/build")
  change=(--set "$candidate")
fi
if [[ $1 == t3 ]]; then
  [[ -x $candidate/bin/t3 ]] || die 'Missing T3 executable.'
else
  [[ -r $candidate/share/systemd/user/$unit && -r $candidate/share/splitcast/production.toml ]] ||
    die 'Missing SplitCast unit or settings.'
fi

if [[ $2 == update && $profile -ef $candidate ]]; then
  echo "Already selected: $candidate"
  exit 0
fi
if [[ $2 == seed ]]; then
  nix-env --profile "$profile" "${change[@]}"
  [[ $profile -ef $candidate ]]
  exit
fi
if [[ $1 == t3 ]]; then
  command=$(systemctl --user show "$unit" -p ExecStart --value)
  [[ $command == *"path=$profile/bin/t3 ;"* ]] || die "Expected $profile/bin/t3 in $unit."
fi
systemctl --user stop "$unit"
state=$(systemctl --user show "$unit" -p ActiveState --value)
# T3 can finish a requested shutdown with exit 130, which systemd reports as failed.
if [[ $1 == t3 && $state == failed ]]; then
  [[ $(systemctl --user show "$unit" -p Result --value) == exit-code &&
    $(systemctl --user show "$unit" -p ExecMainStatus --value) == 130 ]] || die 'T3 shutdown failed.'
else
  [[ $state == inactive ]] || die 'Incomplete stop.'
fi
[[ $(systemctl --user show "$unit" -p MainPID --value) == 0 ]] || die 'Writer still running.'
nix-env --profile "$profile" "${change[@]}"
[[ $profile -ef $candidate ]] || die "Unexpected selection: $profile"
if [[ $1 == t3 ]]; then
  systemctl --user start "$unit"
  systemctl --user is-active --quiet "$unit"
else
  systemctl --user daemon-reload
fi
