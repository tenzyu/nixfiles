set -euo pipefail
repo=https://github.com/tenzyu/nixfiles.git
ref=refs/heads/main
head=$(timeout 60 git ls-remote --exit-code --refs "$repo" "$ref")
rev=${head%%[[:space:]]*}
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1

kernel="git+$repo?ref=main&rev=$rev#nixosConfigurations.neko5.config.boot.kernelPackages.kernel"
build=(nix build --no-update-lock-file --no-write-lock-file --no-accept-flake-config
       --option allow-import-from-derivation false --cores 14
       --builders "" --out-link result --print-out-paths)
if [[ ! -f revision || $(<revision) != "$rev" || ! -e result || ! -e result-modules ]]; then
    # Never compile a complete kernel solely to recover a missing side output.
    if ! "${build[@]}" --max-jobs 0 "$kernel^out,modules"; then
        "${build[@]}" --max-jobs 1 "$kernel^out,modules,kcache"
    fi
    test -e result && test -e result-modules || exit 1
    printf '%s\n' "$rev" > revision.tmp
    mv -T revision.tmp revision
fi

# Retry independently after CI publishes the seed. The local NAR must match
# a signature from the public cache even when it was built locally.
if [[ -f admitted && $(<admitted) == "$rev" && -e public-kcache && -e result-kcache && -r shared/index ]]; then
    exit 0
fi
"${build[@]}" --max-jobs 0 "$kernel^kcache" || exit 0
seed=$(readlink -e result-kcache)
nix store verify --sigs-needed 1 --substituter "$SEED_URL" \
    --option trusted-public-keys "$SEED_KEY" "$seed" || exit 0
python3 "$SEED_CODEC" promote "$seed" shared
nix-store --realise "$seed" --add-root public-kcache --indirect >/dev/null
printf '%s\n' "$rev" > admitted.tmp
mv -T admitted.tmp admitted
