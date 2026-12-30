set -euo pipefail
repo=https://github.com/tenzyu/nixfiles.git
ref=refs/heads/main
head=$(timeout 60 git ls-remote --exit-code --refs "$repo" "$ref")
rev=${head%%[[:space:]]*}
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1

flake="git+$repo?ref=main&rev=$rev"
producer="$flake#checks.x86_64-linux.cache-producer"
options=(--no-update-lock-file --no-write-lock-file --no-accept-flake-config
         --option allow-import-from-derivation false)
build=(nix build "${options[@]}" --cores "$KERNEL_CORES" --builders "" --print-out-paths)
requests=$(nix eval "${options[@]}" --json "$producer.requests" |
    jq -er '.[] | [.root, .outputs, .seed] | @tsv')

status=0
seedRoot=
while IFS=$'\t' read -r root outputs seedOutput; do
    [[ $root =~ ^[a-zA-Z0-9_-]+$ ]] || exit 1
    if [[ -n $seedOutput ]]; then
        [[ -z $seedRoot && $seedOutput =~ ^[a-zA-Z0-9_-]+$ ]] || exit 1
        seedRoot=$root
        output=$seedOutput
    fi
    "${build[@]}" --max-jobs 1 --out-link "$root" "$producer.targets.$root$outputs" || status=1
done <<< "$requests"

[[ -n $seedRoot ]] || exit 1
if "${build[@]}" --max-jobs 0 --out-link "$seedRoot" "$producer.targets.$seedRoot^$output"; then
    seed=$(readlink -e "$seedRoot-$output")
    if [[ ! $seed -ef current-kcache || ! -r shared/index ]]; then
        nix store verify "$seed"
        nix path-info --json --json-format 1 "$seed" |
            jq -e --arg seed "$seed" '.[$seed] | .ultimate == true and .references == []' >/dev/null
        python3 "$SEED_CODEC" promote "$seed" shared
        nix-store --realise "$seed" --add-root current-kcache --indirect >/dev/null
    fi
fi
exit "$status"
