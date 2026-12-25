set -euo pipefail
producer=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export fixture_rev=0123456789abcdef0123456789abcdef01234567
export KERNEL_CORES=9 SEED_CODEC=codec
timeout() { shift; "$@"; }
git() {
    [[ $* == "ls-remote --exit-code --refs https://github.com/tenzyu/nixfiles.git refs/heads/main" ]] || return 1
    printf '%s\trefs/heads/main\n' "$fixture_rev"
}
nix() {
    if [[ $1 == store ]]; then
        [[ $* == "store verify $PWD/seed-$fixture_rev" && -z ${CORRUPT:-} ]]
        return
    fi
    if [[ $1 == path-info ]]; then
        printf '{"%s":{"ultimate":%s,"references":[]}}\n' "$PWD/seed-$fixture_rev" "${LOCAL:-true}"
        return
    fi
    local ref="git+https://github.com/tenzyu/nixfiles.git?ref=main&rev=$fixture_rev"
    local producer="$ref#checks.x86_64-linux.cache-producer"
    if [[ $1 == eval && ${*: -1} == "$producer.requests" ]]; then
        echo '[{"root":"rom"},{"root":"jay"},{"root":"extra"},{"root":"result","outputs":"^out,modules"}]'
        return
    fi
    local kernel="$producer.targets.result"
    local target=${*: -1}
    local root=${target##*.}
    [[ ${*: -2:1} == "${root%%^*}" ]] || exit 2
    [[ $* == *"--builders  "* && $* == *"--cores 9"* ]] || exit 2
    case ${*: -1} in
        "$producer.targets.jay")
            [[ -z ${FAIL_JAY:-} ]] || return 1
            touch jay ;;
        "$producer.targets.rom") touch rom ;;
        "$producer.targets.extra") touch extra ;;
        "$kernel^out,modules")
            [[ $* == *"--max-jobs 1"* ]] || exit 2
            if [[ -z ${CACHED:-} ]]; then
                echo "$fixture_rev" >> builds
                [[ -z ${FAIL:-} ]] || return 1
                touch "seed-$fixture_rev"
            fi
            touch result result-modules ;;
        "$kernel^kcache")
            [[ $* == *"--max-jobs 0"* && -e seed-$fixture_rev ]] || return 1
            ln -sfn "seed-$fixture_rev" result-kcache ;;
        *) exit 2 ;;
    esac
}
python3() {
    [[ $* == "codec promote $PWD/seed-$fixture_rev shared" ]] || exit 2
    mkdir -p shared
    touch shared/index
    echo promoted >> promotions
}
nix-store() {
    [[ $* == "--realise $PWD/seed-$fixture_rev --add-root current-kcache --indirect" ]] || exit 2
    ln -sfn "seed-$fixture_rev" current-kcache
}
export -f timeout git nix python3 nix-store
if FAIL_JAY=1 bash "$producer"; then exit 1; fi
[[ -e rom && -e extra && -e result && -e result-modules && -e current-kcache && -e shared/index ]]
CACHED=1 bash "$producer"
[[ -e jay && $(wc -l < builds) == 1 && $(wc -l < promotions) == 1 ]]
previous=$fixture_rev
fixture_rev=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
if FAIL=1 bash "$producer"; then exit 1; fi
[[ current-kcache -ef seed-$previous ]]
CACHED=1 bash "$producer"
[[ current-kcache -ef seed-$previous && $(wc -l < builds) == 2 ]]
if CORRUPT=1 bash "$producer"; then exit 1; fi
if LOCAL=false CACHED=1 bash "$producer"; then exit 1; fi
[[ current-kcache -ef seed-$previous && $(wc -l < promotions) == 1 ]]
CACHED=1 bash "$producer"
[[ current-kcache -ef seed-$fixture_rev && $(wc -l < promotions) == 2 ]]
