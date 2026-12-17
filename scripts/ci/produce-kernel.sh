set -euo pipefail
repository=tenzyu/nixfiles
repo="https://github.com/$repository.git"
if head=$(timeout 60 git ls-remote --exit-code --refs "$repo" refs/heads/main); then
    rev=${head%%[[:space:]]*}
    sourceRef="git+$repo?ref=main&rev=$rev"
else
    echo "Git main lookup failed, trying the GitHub commits API" >&2
    rev=$(curl --disable --fail --silent --show-error --max-time 30 \
        -H 'Accept: application/vnd.github.sha' \
        "https://api.github.com/repos/$repository/commits/main")
    sourceRef="tarball+https://codeload.github.com/$repository/tar.gz/$rev"
fi
[[ $rev =~ ^[a-f0-9]{40}$ ]] || { echo "Invalid main revision" >&2; exit 1; }

kernel="$sourceRef#nixosConfigurations.neko5.config.boot.kernelPackages.kernel"
build=(nix build --no-update-lock-file --no-write-lock-file --no-accept-flake-config
       --option allow-import-from-derivation false --cores "$KERNEL_CORES"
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
if [[ -f admitted && $(<admitted) == "$rev" && public-kcache -ef result-kcache && -r shared/index ]]; then
    exit 0
fi
fresh=(--option narinfo-cache-negative-ttl 0 --option narinfo-cache-positive-ttl 0)
if ! "${build[@]}" --max-jobs 0 "${fresh[@]}" "$kernel^kcache"; then
    echo "Kernel seed unavailable: rev=$rev, retrying without compilation" >&2
    exit 0
fi
seed=$(readlink -e result-kcache)
if [[ $seed -ef public-kcache && -r shared/index ]]; then
    echo "Kernel seed unchanged: $seed"
else
    if ! nix path-info --store "$SEED_URL" "${fresh[@]}" "$seed" >/dev/null; then
        echo "Kernel seed pending: public metadata unavailable for $seed" >&2
        exit 0
    fi
    nix store verify --sigs-needed 1 --substituter "$SEED_URL" "${fresh[@]}" \
        --option trusted-public-keys "$SEED_KEY" "$seed" || {
        status=$?
        echo "Kernel seed rejected: verify=$status path=$seed, retaining previous backend" >&2
        exit "$status"
    }
    python3 "$SEED_CODEC" promote "$seed" shared
    nix-store --realise "$seed" --add-root public-kcache --indirect >/dev/null
    echo "Kernel seed admitted: $seed"
fi
printf '%s\n' "$rev" > admitted.tmp
mv -T admitted.tmp admitted
