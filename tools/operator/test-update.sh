# Exercise the credential boundary without any real credentials or network.
set -euo pipefail
script=$(realpath "$1")
scratch=$(mktemp -d)
CHMOD=$(command -v chmod)
RM=$(command -v rm)
trap '"$RM" -rf -- "$scratch"' EXIT
mkdir "$scratch/bin"
export FIXTURE="$scratch" PATH="$scratch/bin"
bash_path=$BASH
cat_stub() { printf '#!%s\n%s\n' "$bash_path" "$2" > "$scratch/bin/$1"; }
cat_stub nix '
printf "%s\n" "$@" > "$FIXTURE/args"
[[ $NIX_CONFIG == "$EXPECTED_CONFIG" ]] || exit 70
exit "${NIX_EXIT:-0}"'
cat_stub gh '
[[ $* == "auth token --hostname github.com" ]] || exit 71
case "${AUTH_MODE:-ok}" in
  ok) echo ghp_fixture_secret ;;
  invalid) printf "bad\nconfig" ;;
  empty) : ;;
  failed) exit 1 ;;
esac'
# Use absolute utilities because PATH contains only our stubs.
"$CHMOD" +x "$scratch/bin/nix" "$scratch/bin/gh"
export NIX_CONFIG='max-jobs = 0'
export EXPECTED_CONFIG=$'max-jobs = 0\nextra-access-tokens = github.com=ghp_fixture_secret'
"$bash_path" -x "$script" nixpkgs home-manager > "$scratch/log" 2>&1
[[ $(<"$scratch/args") == $'flake\nupdate\nnixpkgs\nhome-manager' ]]
[[ $(<"$scratch/log") != *ghp_fixture_secret* ]]
[[ $NIX_CONFIG == 'max-jobs = 0' ]]
"$bash_path" "$script"
[[ $(<"$scratch/args") == $'flake\nupdate' ]]
status=0
NIX_EXIT=42 "$bash_path" "$script" || status=$?
[[ $status == 42 ]]
"$RM" "$scratch/args"
for mode in invalid empty failed; do
  if AUTH_MODE=$mode "$bash_path" "$script" > "$scratch/log" 2>&1; then exit 72; fi
  [[ ! -e $scratch/args && $(<"$scratch/log") == *'gh auth login --hostname github.com'* ]]
done
"$RM" "$scratch/bin/gh"
if "$bash_path" "$script" > "$scratch/log" 2>&1; then exit 73; fi
[[ ! -e $scratch/args && $(<"$scratch/log") == *'GitHub CLI (gh) is required'* ]]
printf '%s\n' 'Authenticated flake update tests passed'
