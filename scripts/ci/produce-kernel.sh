set -euo pipefail
repo=https://github.com/tenzyu/nixfiles.git
ref=refs/heads/main
head=$(timeout 60 git ls-remote --exit-code --refs "$repo" "$ref")
rev=${head%%[[:space:]]*}
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1

flake="git+$repo?ref=main&rev=$rev"
host="$flake#nixosConfigurations.neko5.config"
kernel="$host.boot.kernelPackages.kernel"
build=(nix build --no-update-lock-file --no-write-lock-file --no-accept-flake-config
       --option allow-import-from-derivation false --cores "$KERNEL_CORES"
       --builders "" --print-out-paths)

status=0
"${build[@]}" --max-jobs 1 --out-link rom "$flake#operator-rom" || status=1
"${build[@]}" --max-jobs 1 --out-link jay "$host.local.jay.package" || status=1

if ! "${build[@]}" --max-jobs 0 --out-link result "$kernel^out,modules"; then
    "${build[@]}" --max-jobs 1 --out-link result "$kernel^out,modules,kcache" || status=1
fi

if "${build[@]}" --max-jobs 0 --out-link result "$kernel^kcache"; then
    seed=$(readlink -e result-kcache)
    if [[ ! $seed -ef current-kcache || ! -r shared/index ]]; then
        nix store verify "$seed"
        nix path-info --json --json-format 1 "$seed" |
            jq -e --arg seed "$seed" '.[$seed] | .ultimate == true and .references == []' >/dev/null
        python3 "$SEED_CODEC" promote "$seed" shared
        nix-store --realise "$seed" --add-root current-kcache --indirect >/dev/null
    fi
fi
exit "$status"
