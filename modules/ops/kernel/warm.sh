set -euo pipefail
kernel_dir=$(dirname -- "${BASH_SOURCE[0]}")
case ${1-full} in
    full) incremental=false ;;
    incremental) incremental=true ;;
    *) echo "Usage: just kernel warm [full|incremental]" >&2; exit 2 ;;
esac
[[ $(uname -n) == neko7 ]] || { echo "Run on neko7" >&2; exit 1; }
export NIX_REMOTE=daemon
cores=$(nix eval --json -f "$kernel_dir"/_cache.nix cores)
build=(nix build --no-link --no-update-lock-file --no-write-lock-file
       --max-jobs 1 --cores "$cores" --builders '' --print-out-paths -L)
kernel=.#nixosConfigurations.neko5.config.boot.kernelPackages.kernel
"${build[@]}" "$kernel^out,modules,kcache"
drv=$(nix eval --raw "$kernel.drvPath")
echo "Reference $drv"
cat /proc/loadavg
replay() {
    local result
    result=$("${build[@]}" --impure -f "$kernel_dir"/_warm.nix \
        --argstr reference "$drv" --argstr run "$(cat /proc/sys/kernel/random/uuid)" --arg incremental "$incremental" --arg trace "$1")
    echo "Report $result/result.json"
    cat "$result/result.json"
    if [[ $incremental == true ]]; then exit 0; fi
    misses=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["misses"])' "$result/result.json")
}
replay false
if (( misses )); then
    echo "Repeating with ccache logging. Only the first run measures time." >&2
    measured=$misses
    replay true
    if (( measured != misses )); then
        echo "Miss counts differ ($measured measured, $misses traced). Classes describe only the trace." >&2
    fi
fi
