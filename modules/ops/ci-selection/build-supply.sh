set -euo pipefail
build=(nix build -L --no-link --option allow-import-from-derivation false)
case "$KIND" in
    check) exec "${build[@]}" ".#$TARGET" ;;
    image)
        out=$("${build[@]}" --option sandbox true --option sandbox-fallback false --print-out-paths ".#$TARGET")
        test -s "$out/nixos.qcow2"
        test -s "$out/metadata.tar.xz"
        "${build[@]}" ".#packages.x86_64-linux.$GUEST" ".#checks.x86_64-linux.$CHECK"
        ;;
    artifact)
        log="$RUNNER_TEMP/workload-build.log"
        if ! out=$("${build[@]}" --print-out-paths ".#$TARGET" 2>"$log"); then
            tail -n 150 "$log" >&2
            exit 1
        fi
        tail -n 40 "$log" >&2
        case "${TARGET##*.}" in
            *-minecraft-system)
                test -x "$out/init"
                test -x "$out/bin/switch-to-configuration"
                ;;
            *-t3-runtime) test -x "$out/bin/t3" ;;
            *-splitcast-runtime)
                unit="$out/share/systemd/user/splitcast-production.service"
                test -r "$out/share/splitcast/production.toml"
                grep -E '^ExecStart=.*splitcast-migration-gated' "$unit"
                if grep -q '^WantedBy=' "$unit"; then exit 1; fi
                ;;
            *) exit 2 ;;
        esac
        ;;
    *) exit 2 ;;
esac
