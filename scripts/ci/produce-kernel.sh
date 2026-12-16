set -euo pipefail
repo=https://github.com/tenzyu/nixfiles.git
ref=refs/heads/main
head=$(timeout 60 git ls-remote --exit-code --refs "$repo" "$ref")
rev=${head%%[[:space:]]*}
[[ $rev =~ ^[a-f0-9]{40}$ ]] || exit 1

# Nix registers the result links as GC roots. Retry after a failed build
# or a missing output even when the main revision has not changed.
if [[ -f revision && $(<revision) == "$rev" &&
      -e result && -e result-modules && -e result-kcache ]]; then
    exit 0
fi
echo "Building neko5 kernel from $rev"
nix build --no-update-lock-file --no-write-lock-file --no-accept-flake-config \
    --option allow-import-from-derivation false --max-jobs 1 --cores 14 \
    --builders "" --out-link result --print-out-paths \
    "git+$repo?ref=main&rev=$rev#nixosConfigurations.neko5.config.boot.kernelPackages.kernel^out,modules,kcache"
for path in result result-modules result-kcache; do test -e "$path"; done
printf '%s\n' "$rev" > revision.tmp
mv -T revision.tmp revision
