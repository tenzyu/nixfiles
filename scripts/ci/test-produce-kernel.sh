# Run the producer twice without the network or daemon, then simulate GC and a failed build.
set -euo pipefail
producer=$(realpath "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export fixture_rev=0123456789abcdef0123456789abcdef01234567
timeout() {
    shift
    "$@"
}
git() {
    [[ $* == "ls-remote --exit-code --refs https://github.com/tenzyu/nixfiles.git refs/heads/main" ]] || return 1
    printf '%s\trefs/heads/main\n' "$fixture_rev"
}
nix() {
    [[ $* == *"--max-jobs 1 --cores 14"* && ${*: -1} == "git+https://github.com/tenzyu/nixfiles.git?ref=main&rev=$fixture_rev#nixosConfigurations.neko5.config.boot.kernelPackages.kernel^out,modules,kcache" ]] || return 1
    echo "$fixture_rev" >> builds
    [[ -z ${FAIL:-} ]] || return 1
    touch result result-modules result-kcache
}
export -f timeout git nix
bash "$producer"
bash "$producer"
[[ $(wc -l < builds) == 1 ]]
rm result-modules
bash "$producer"
[[ $(wc -l < builds) == 2 ]]
previous=$fixture_rev
fixture_rev=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
if FAIL=1 bash "$producer"; then exit 1; fi
[[ $(<revision) == "$previous" ]]
bash "$producer"
[[ $(<revision) == "$fixture_rev" ]]
