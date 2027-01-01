# Bootstrap only on explicit request. Never evaluate a checkout during activation.
if [[ $# != 1 ]]; then echo "usage: harness release init CHECKOUT" >&2; exit 2; fi
repo=$(realpath -- "$1")
revision=$(git -C "$repo" rev-parse --verify 'HEAD^{commit}')
umask 077
state="$HOME/.local/state/agent-harness"
mkdir -p "$state"
exec 9>"$state/lock"
flock 9
tmp=$(mktemp -d "$state/init.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

# Use the harness checkout's own locked nixpkgs and release implementation.
nix build --no-update-lock-file --out-link "$tmp/build" --expr "$(<"$managerExpr")" \
  --argstr ref "git+file://$repo?rev=$revision" --argstr home "$HOME" --argstr system "$hostSystem"

# Move an existing bootstrap selection into a GC-rooted generation before
# native profile activation retires the managed bootstrap link.
if [[ -e $state/selected && ! -L $state/selected ]]; then
  echo "Refusing to replace unmanaged selection" >&2
  exit 1
fi
if [[ ! -e $state/profile ]]; then
  initial="$tmp/build/initial"
  if [[ -x $state/selected/bin/harness ]]; then initial="$state/selected"; fi
  nix-env --profile "$state/profile" --set "$(realpath "$initial")"
elif [[ -e $state/selected && ! $state/selected -ef $state/profile ]]; then
  echo "Selection differs from existing profile. Inspect both before migrating." >&2
  exit 1
fi
nix-env --profile "$state/manager" --set "$(realpath "$tmp/build")"
ln -s profile "$tmp/selected"
mv -Tf "$tmp/selected" "$state/selected"
