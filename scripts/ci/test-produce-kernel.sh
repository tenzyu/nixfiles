# Exercise the timer with no daemon or network.
set -euo pipefail
producer=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export fixture_rev=0123456789abcdef0123456789abcdef01234567
export KERNEL_CORES=9 SEED_KEY=pinned SEED_URL=https://fixture.invalid SEED_CODEC=codec
timeout() { shift; "$@"; }
git() {
    [[ $* == "ls-remote --exit-code --refs https://github.com/tenzyu/nixfiles.git refs/heads/main" ]] || return 1
    [[ -z ${GIT_DOWN:-} ]] || return 128
    printf '%s\trefs/heads/main\n' "$fixture_rev"
}
curl() {
    [[ -n ${GIT_DOWN:-} && $* == *"Accept: application/vnd.github.sha https://api.github.com/repos/tenzyu/nixfiles/commits/main" ]] || exit 3
    [[ -z ${API_DOWN:-} ]] || return 22
    printf '%s' "${API_REPLY:-$fixture_rev}"
}
nix() {
    local fresh="--option narinfo-cache-negative-ttl 0 --option narinfo-cache-positive-ttl 0"
    if [[ $1 == path-info ]]; then
        [[ $* == "path-info --store $SEED_URL $fresh $PWD/result-kcache" ]] || exit 3
        [[ -n ${PUBLISHED:-} ]]
        return
    fi
    if [[ $1 == store ]]; then
        [[ $* == "store verify --sigs-needed 1 --substituter $SEED_URL $fresh --option trusted-public-keys pinned $PWD/result-kcache" ]] || exit 3
        [[ -n ${SIGNED:-} ]] || return 2
        return 0
    fi
    local sourceRef="git+https://github.com/tenzyu/nixfiles.git?ref=main&rev=$fixture_rev"
    if [[ -n ${GIT_DOWN:-} ]]; then
        sourceRef="tarball+https://codeload.github.com/tenzyu/nixfiles/tar.gz/$fixture_rev"
    fi
    [[ ${*: -1} == "$sourceRef#nixosConfigurations.neko5.config.boot.kernelPackages.kernel^"* ]] || exit 2
    case ${*: -1} in
        *^out,modules)
            [[ $* == *"--max-jobs 0"* && -n ${CACHED:-} ]] || return 1
            touch result result-modules ;;
        *^out,modules,kcache)
            [[ $* == *"--max-jobs 1"* && $* == *"--cores 9"* ]] || exit 2
            echo "$fixture_rev" >> builds
            [[ -z ${FAIL:-} ]] || return 1
            touch result result-modules result-kcache ;;
        *^kcache) [[ $* == *"--max-jobs 0 $fresh"* && -e result-kcache ]] ;;
        *) exit 2 ;;
    esac
}
python3() {
    [[ $* == "codec promote $PWD/result-kcache shared" ]] || exit 2
    mkdir -p shared
    touch shared/index
}
nix-store() {
    [[ $* == "--realise $PWD/result-kcache --add-root public-kcache --indirect" ]] || exit 2
    ln -sfn result-kcache public-kcache
}
export -f timeout git curl nix python3 nix-store
bash "$producer"
[[ ! -e shared && ! -e public-kcache ]]
export PUBLISHED=1
status=0
bash "$producer" || status=$?
[[ $status == 2 && ! -e admitted && ! -e shared ]]
export SIGNED=1
bash "$producer"
[[ -e public-kcache && -e shared/index && $(wc -l < builds) == 1 ]]
rm admitted
PUBLISHED= SIGNED= bash "$producer"
[[ $(<admitted) == "$fixture_rev" ]]
rm result-modules
bash "$producer"
[[ $(wc -l < builds) == 2 ]]
previous=$fixture_rev
fixture_rev=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
if FAIL=1 bash "$producer"; then exit 1; fi
[[ $(<revision) == "$previous" ]]
rm result-kcache
CACHED=1 bash "$producer"
[[ $(<revision) == "$fixture_rev" && $(wc -l < builds) == 3 ]]

export GIT_DOWN=1
previous=$fixture_rev
fixture_rev=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
if API_DOWN=1 bash "$producer"; then exit 1; fi
if API_REPLY=main bash "$producer"; then exit 1; fi
[[ $(<revision) == "$previous" && $(wc -l < builds) == 3 ]]
bash "$producer"
[[ $(<revision) == "$fixture_rev" && $(<admitted) == "$fixture_rev" && $(wc -l < builds) == 4 ]]
bash "$producer"
[[ $(wc -l < builds) == 4 ]]
