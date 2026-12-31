set -euo pipefail
repo=https://github.com/tenzyu/nixfiles.git
ref=refs/heads/main
# Consume exactly one immutable request. Boot and operator requests still
# reconcile the current tip. Publish the selection before dropping its marker.
publish() {
    printf '%s\n' "$1" > "$KERNEL_QUEUE/current.tmp"
    mv -f "$KERNEL_QUEUE/current.tmp" "$KERNEL_QUEUE/current"
}
finish() {
    local result=$?
    if (( result != 0 )) && [[ -n $requested ]]; then publish "failed $requested"; fi
    if [[ -n ${graph:-} ]]; then rm -rf -- "$graph"; fi
}
trap finish EXIT
shopt -s nullglob
pending=("$KERNEL_QUEUE"/pending-*)
marker=${pending[0]:-"$KERNEL_QUEUE/pending"}
requested=
if [[ $marker == "$KERNEL_QUEUE"/pending-* ]]; then
    requested=${marker##*-}
    [[ $requested =~ ^[a-f0-9]{40}$ ]] || exit 1
    publish "$requested"
fi
if [[ -d $marker ]]; then rmdir "$marker"; fi
head=$(timeout 60 git ls-remote --exit-code --refs "$repo" "$ref")
rev=${head%%[[:space:]]*}
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1

if [[ -z $requested ]]; then
    publish "$rev"
elif [[ $requested != "$rev" ]]; then
    # Never evaluate an arbitrary commit supplied by a client. Fetch only
    # main's commit graph, without blobs, trees or additional refs.
    graph=$(mktemp -d)
    git init -q --bare "$graph"
    timeout 120 git -C "$graph" fetch --no-tags --filter=tree:0 "$repo" "$ref"
    if ! git -C "$graph" merge-base --is-ancestor "$requested" FETCH_HEAD; then
        echo "Requested revision $requested is not reachable from main ($rev)" >&2
        exit 1
    fi
    rev=$requested
fi
echo "Building main revision $rev"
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
