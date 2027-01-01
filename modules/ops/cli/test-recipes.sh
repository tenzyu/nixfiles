# Run real just recipes against a disposable home and an allowlisted tool path.
set -euo pipefail
unset JUSTFILE JUST_ARGUMENTS JUST_DRY_RUN JUST_LIST_SUBMODULES
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME="$scratch/home" XDG_STATE_HOME="$scratch/state" FIXTURE="$scratch"
export PROFILE="$XDG_STATE_HOME/nix/profiles/t3-runtime"
mkdir -p "$HOME" "$scratch/bin" "$scratch"/{old,new}/bin
for tool in bash just jq tail mktemp flock mkdir readlink rm awk ln sed rmdir realpath env; do
  executable=$(type -P "$tool")
  ln -s "$executable" "$scratch/bin/$tool"
done
for tool in hostname id git nix nix-env nixos-rebuild systemctl sudo stat nixos-container gh harness incus game journalctl curl nixfiles-cache-trust; do
  printf '#!%s\n' "$BASH" > "$scratch/bin/$tool"
  cat >> "$scratch/bin/$tool" <<'MOCK'
set -eu
tool=${0##*/}
echo "$tool $*" >> "$FIXTURE/calls"
[[ $tool != "${FAIL:-}" && $* != "${FAIL:-_}" ]] || exit 71
case "$tool" in
  hostname) echo "${NODE:-neko7}" ;;
  id) echo "${ACCOUNT:-tenzyu}" ;;
  git) [[ $* == "ls-files --others --exclude-standard" ]] ;;
  nix)
    case "$*" in
      "eval --no-update-lock-file --no-write-lock-file --json .#configured.neko7.tenzyu.entries --apply "*)
        echo '[["git.delta","/nix/store/fixture-delta"],["hello","/nix/store/fixture-hello"]]'
        exit 0 ;;
      'run --no-update-lock-file --no-write-lock-file .#configured.neko7.tenzyu.packages."hello" --') exit 0 ;;
      'run --no-update-lock-file --no-write-lock-file .#configured.neko7.tenzyu.packages."git.delta" -- --version two words')
        [[ $# == 7 && $7 == "two words" ]]
        exit ;;
      "build --no-update-lock-file --no-write-lock-file --no-link --print-out-paths .#neko7-t3-runtime") exit 0 ;;
      "build "*".#checks.x86_64-linux.architecture") exit 0 ;;
      "build "*".#checks.x86_64-linux.broken") exit 79 ;;
      "log .#checks.x86_64-linux.broken") exit 0 ;;
    esac
    [[ $1 == build && $2 == --no-update-lock-file && $3 == --no-write-lock-file && $4 == --out-link ]] || exit 79
    ln -s "$FIXTURE/new" "$5"
    ;;
  nix-env)
    [[ $1 == --profile && $2 == "$PROFILE" ]]
    case "$3" in
      --list-generations)
        if [[ -z ${FIRST:-} ]]; then echo '  1  previous'; fi
        echo '  2  date (current)' ;;
      --set) ln -sfn "$4" "$2" ;;
      --switch-generation) ln -sfn "$2-$4-link" "$2" ;;
      *) exit 72 ;;
    esac ;;
  systemctl)
    case "$*" in
      *FragmentPath*) echo "${UNIT_PATH:-$PROFILE/share/systemd/user/splitcast-production.service}" ;;
      *ExecStart*) echo "{ path=$PROFILE/bin/t3 ; argv[]=... ; }" ;;
      *ActiveState*) echo "${STATE:-inactive}" ;;
      *ExecMainStatus*) echo "${EXIT_STATUS:-1}" ;;
      *Result*) echo "${RESULT:-exit-code}" ;;
      *MainPID*) echo "${PID:-0}" ;;
    esac ;;
  nixos-container) readlink -e "$PROFILE" ;;
  sudo)
    [[ $* == 'bash -euo pipefail -s -- '* ]] || exit 99
    # Run only the inner command in this fake PATH. Redirect its absolute fixture paths.
    sed -e "s|/run/nixfiles-game-locks|$FIXTURE/locks|g" \
        -e "s|/nix/var/nix/profiles/per-container/neko7-mc/system|$PROFILE|g" |
      bash -euo pipefail -s -- "${@:6}" ;;
  stat)
    case "$*" in
      -fLc*) echo tmpfs ;;
      *%u:%a*) echo 0:750 ;;
      *minecraft.lock) echo root:wheel:440:1 ;;
      *) echo root:wheel:750 ;;
    esac ;;
  gh) exit 99 ;;
esac
MOCK
  chmod +x "$scratch/bin/$tool"
done
touch "$scratch"/{old,new}/bin/t3
chmod +x "$scratch"/{old,new}/bin/t3
export PATH="$scratch/bin"
: > "$scratch/calls"
reject() {
  if just "$@" >"$scratch/out" 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
}
reset_calls() { : > "$scratch/calls"; }
absent() { [[ $(<"$scratch/calls") != *"$1"* ]]; }
just > "$scratch/help"
just --dump --dump-format json > "$scratch/schema"
jq -e '
  (.modules.t3.recipes | has("update") and has("generations") and has("rollback") and (has("build") | not)) and
  (.recipes | has("contracts") and has("check") and has("realise") and has("update"))
' "$scratch/schema" > /dev/null
just help > "$scratch/all"
[[ $(<"$scratch/all") == *configured:* ]]
just help configured run > "$scratch/run"
[[ $(<"$scratch/run") == *'host user key'* ]]
just help t3 update > "$scratch/update"
[[ $(<"$scratch/update") == *'user-release.sh t3 update'* ]]
just --one help update > "$scratch/lock"
[[ $(<"$scratch/lock") == *'system/update.sh'*'catppuccin/refresh.sh'* ]]
just help switch > "$scratch/system"
[[ $(<"$scratch/system") == *'--rollback HOST GENERATION'* ]]
just --one help remote plan > "$scratch/plan"
[[ $(<"$scratch/plan") == *'installable output="out"'* ]]
reject help lock
reject help t3 unknown
reject configured list neko7 'alice.bob'
reject configured run neko7 tenzyu 'git.delta#bad'
reject configured run neko7 tenzyu 'bad/key'
reject help t3 update switch
reject t3 build
reject lock update
reject help misspelled
reject help --command
jq -r '.modules | keys[]' "$scratch/schema" > "$scratch/modules"
while read -r group; do
  just "$group" > "$scratch/group"
  just --list "$group" > "$scratch/expected"
  [[ -s $scratch/group && $(<"$scratch/group") == "$(<"$scratch/expected")" ]]
  just --one help "$group" > "$scratch/menu"
  just --usage "$group" > "$scratch/usage"
  [[ $(<"$scratch/menu") == "$(<"$scratch/usage")" ]]
  reject "$group" misspelled
  just "$group" --help > "$scratch/group-help" < /dev/null
done < "$scratch/modules"
[[ $(<"$scratch/help") == *t3* && $(<"$scratch/all") == *t3:* && $(<"$scratch/all") == *rollback* ]]
reject t3 update --help
reject splitcast update --help
reject harness update --help
reject minecraft rollback --help
reject t3 update invalid
reject t3 seed invalid
reject t3 info invalid
reject t3 generations invalid
reject t3 rollback invalid
reject t3 switch
reject splitcast update bogus
reject harness update
reject harness switch unexpected
reject minecraft deploy
reject minecraft rollback no
reject minecraft backup extra
reject mcp storage invalid
reject mcp provision missing bad
reject mcp probe relative
reject mcp storage --help
reject lab launch --help
reject desktop portal 0
reject harness check --help
reject lab stop ""
reject lab launch 'one/../../two'
reject desktop audit 0
reject desktop wakeups --help
reject store clean invalid
reject cache trust
reject cache trust invalid
reject diagnostics failed invalid
reject persist clean /persist/
reject persist clean /persist/path/../other
reject persist clean /tmp/other
reject update --help
reject update "two words"
reject --one update --help
reject --one lab stop fixture switch
reject --one splitcast update t3 rollback
reject --one t3 rollback update
reject --one t3 update switch
[[ ! -s $scratch/calls && ! -e $XDG_STATE_HOME ]]

mkdir -p "$scratch/store/ops/cli"
sed "s|/run/current-system/sw/bin/nixos-rebuild|$scratch/bin/nixos-rebuild|g" \
  modules/ops/cli/store.just > "$scratch/store/ops/cli/store.just"
just --justfile "$scratch/store/ops/cli/store.just" generations
[[ $(<"$scratch/calls") == "nixos-rebuild list-generations" ]]
reset_calls

just configured list neko7 tenzyu > "$scratch/configured"
[[ $(<"$scratch/configured") == $'git.delta\t/nix/store/fixture-delta\nhello\t/nix/store/fixture-hello' ]]
just configured run neko7 tenzyu hello
just configured run neko7 tenzyu git.delta --version "two words"
reset_calls
just --one realise neko7-t3-runtime
[[ $(<"$scratch/calls") == "nix build --no-update-lock-file --no-write-lock-file --no-link --print-out-paths .#neko7-t3-runtime" ]]
reset_calls
just --one check architecture verbose
[[ $(<"$scratch/calls") == *"nix build -L --keep-going"*".#checks.x86_64-linux.architecture" ]]
reset_calls
reject check broken
[[ $(<"$scratch/calls") == *"nix build --keep-going"*".#checks.x86_64-linux.broken"*'nix log .#checks.x86_64-linux.broken' ]]
reset_calls
reject check architecture switch
absent nix
reset_calls
just --one t3 generations
[[ $(<"$scratch/calls") == *"nix-env --profile $PROFILE --list-generations" ]]

reset_calls
just lab launch fixture
just lab stop fixture
just minecraft send 'say hello; echo unsafe'
just harness update "$HOME"
just harness status
just harness switch
just harness rollback
[[ $(<"$scratch/calls") == "incus launch images:debian/13 lab:fixture --ephemeral
incus stop lab:fixture
game send minecraft say hello; echo unsafe
harness release update $HOME
harness release status
harness release switch
harness release rollback" ]]

reset_calls
NODE=elsewhere reject t3 seed
ACCOUNT=root reject t3 seed
reject t3 update
reject t3 rollback
absent 'nix '
absent systemctl
just t3 seed
[[ $PROFILE -ef $scratch/new ]]
absent systemctl
reset_calls
reject t3 seed
absent 'nix '
just t3 update
absent systemctl
ln -sfn "$scratch/old" "$PROFILE"
for fail in nix '--user stop t3code-neko7.service' '--user show t3code-neko7.service -p MainPID --value'; do
  reset_calls
  FAIL="$fail" reject t3 update
  absent 'nix-env'
  absent 'systemctl --user start'
done
reset_calls
PID=3 reject t3 update
absent 'nix-env'
reset_calls
STATE=deactivating reject t3 update
absent 'nix-env'
reset_calls
STATE=failed reject t3 update
STATE=failed EXIT_STATUS=130 RESULT=timeout reject t3 update
STATE=failed EXIT_STATUS=130 PID=3 reject t3 update
absent 'nix-env'
reset_calls
STATE=failed EXIT_STATUS=130 just t3 update
[[ $PROFILE -ef $scratch/new ]]
[[ $(<"$scratch/calls") == *'ExecMainStatus'*'MainPID'*'nix-env --profile'*'start t3code-neko7.service'* ]]
ln -sfn "$scratch/old" "$PROFILE"
reset_calls
FAIL=nix-env reject t3 update
absent 'systemctl --user start'
reset_calls
FAIL='--user start t3code-neko7.service' reject t3 update
[[ $PROFILE -ef $scratch/new ]]
absent '--switch-generation'
ln -sfn "$scratch/old" "$PROFILE"
reset_calls
just t3 update
[[ $(<"$scratch/calls") == *'neko7-t3-runtime'*'ExecStart'*'stop t3code-neko7.service'*'ActiveState'*'MainPID'*"nix-env --profile $PROFILE --set $scratch/new"*'start t3code-neko7.service'*'is-active'* ]]
[[ $PROFILE -ef $scratch/new ]]
reset_calls
FIRST=1 reject t3 rollback
absent systemctl
ln -s "$scratch/old" "$PROFILE-1-link"
just t3 rollback
[[ $PROFILE -ef $scratch/old ]]
absent 'nix build'
[[ $(<"$scratch/calls") == *'stop t3code-neko7.service'*'--switch-generation 1'*'start t3code-neko7.service'* ]]
reset_calls
export PROFILE="$XDG_STATE_HOME/nix/profiles/splitcast-production"
ln -s "$scratch/old" "$PROFILE"
mkdir -p "$scratch/new/share/systemd/user" "$scratch/new/share/splitcast"
ln -s "$scratch/new/bin/t3" "$scratch/new/share/systemd/user/splitcast-production.service"
ln -s "$scratch/new/bin/t3" "$scratch/new/share/splitcast/production.toml"
just splitcast update
[[ $(<"$scratch/calls") == *neko7-splitcast-runtime*'stop splitcast-production.service'*'--set'*'daemon-reload'* ]]
absent 'systemctl --user start'
reset_calls
NODE=neko5 reject splitcast start
ACCOUNT=root reject splitcast start
UNIT_PATH="$scratch/other.service" reject splitcast start
absent 'systemctl --user start'
reset_calls
just --one splitcast start
just --one splitcast stop
[[ $(<"$scratch/calls") == *'start splitcast-production.service'*'is-active'*'stop splitcast-production.service'* ]]
absent nix-env

# Never invoke the real manager or sudo, even when running outside a Nix build.
reset_calls
export PROFILE="$scratch/container"
mkdir "$scratch/locks"
ln -s "$scratch/new/bin/t3" "$scratch/new/init"
ln -s "$scratch/old/bin/t3" "$scratch/old/init"
just minecraft seed
reject minecraft seed
rm "$PROFILE"
reset_calls
ln -s "$scratch/old" "$PROFILE"
ln -s "$scratch/new/bin/t3" "$scratch/locks/minecraft.lock"
reject minecraft deploy --backup-verified
absent 'systemctl stop'
rm "$scratch/locks/minecraft.lock"
: > "$scratch/locks/minecraft.lock"
mkdir "$scratch/locks/minecraft.lock.job"
reject minecraft deploy --backup-verified
absent 'systemctl stop'
rmdir "$scratch/locks/minecraft.lock.job"
FAIL='stop container@neko7-mc.service' reject minecraft deploy --backup-verified
[[ -d $scratch/locks/minecraft.lock.job ]]
absent 'nix-env'
rmdir "$scratch/locks/minecraft.lock.job"
reset_calls
just minecraft deploy --backup-verified
[[ $(<"$scratch/calls") == *'neko7-minecraft-system'*'game diagnose minecraft'*'stop container@neko7-mc.service'*'--set'*'start container@neko7-mc.service'*'nixos-container run neko7-mc'* ]]
reset_calls
FIRST=1 reject minecraft rollback --backup-verified
absent 'systemctl stop'
ln -s "$scratch/old" "$PROFILE-1-link"
just minecraft rollback --backup-verified
[[ $PROFILE -ef $scratch/old ]]
absent 'nix build'
