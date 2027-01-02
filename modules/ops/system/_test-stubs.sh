# Shared offline test harness & stubs for test-os.sh and test-remote-realise.sh.
init_fixture() {
  local operator_dir=$1; shift
  export TERM=dumb
  scratch=$(mktemp -d)
  trap 'rm -rf -- "$scratch"' EXIT
  mkdir -p "$scratch/repo/modules/ops" "$scratch/bin" "$scratch/profiles"
  cp -R --no-preserve=mode "$operator_dir" "$scratch/repo/modules/ops/system"
  cd "$scratch/repo"
  export FIXTURE="$scratch" OPERATOR_DIR="$operator_dir" REAL_GREP=$(type -P grep) REAL_READLINK=$(type -P readlink)
  local extra=""
  if (( $# )); then
    mkdir -p "$scratch/blocked"
    for tool in "$@"; do ln -s "$(type -P false)" "$scratch/blocked/$tool"; done
    extra="$scratch/blocked:"
  fi
  export PATH="$scratch/bin:${extra}$PATH"
  sed -i "s|/nix/var/nix/profiles|$FIXTURE/profiles|" modules/ops/system/store-policy.sh
}

stub() { printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$FIXTURE/bin/$1"; chmod +x "$FIXTURE/bin/$1"; }
reset_fixture() { rm -f "$FIXTURE/events" result "$@"; }
expect() { printf '%s\n' "$@" > "$FIXTURE/expected"; cmp "$FIXTURE/expected" "$FIXTURE/events"; }
expect_seq() { local -a steps; read -ra steps <<< "$1"; expect "${steps[@]}"; }
fail_cmd() { if "$@" > "$FIXTURE/stdout"; then echo "unexpected success: $*" >&2; exit 1; fi; }
capture_ui() { TERM=xterm script -qec "stty rows 30 cols 100; $2" /dev/null > "$1"; }
save_evidence() { [[ -z ${OPERATOR_EVIDENCE:-} ]] || cp "$1" "$OPERATOR_EVIDENCE/$2.ansi"; }

require_text() {
  local log=$1 n; shift
  for n; do "$REAL_GREP" -F -- "$n" "$log" >/dev/null || { echo "Missing in $log: $n" >&2; return 1; }; done
}

reject_text() {
  local log=$1 n; shift
  for n; do ! "$REAL_GREP" -F -- "$n" "$log" >/dev/null || { echo "Unexpected in $log: $n" >&2; return 1; }; done
}

check_profile() {
  python3 -c 'import json, os, pathlib, sys
paths = sorted(pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json"))
exec(sys.argv[1], {"paths": paths, "reports": [json.loads(p.read_text()) for p in paths]})' "$1"
}

stub_grep() {
  local m='ssh-ng://nixbuilder@neko7 x86_64-linux /root/.ssh/neko7-nixbuilder 4 1 big-parallel - -'
  case "$1" in
    local)  stub grep '[[ $* == "-qvE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60; [[ ${REMOTE:-0} == 1 ]]' ;;
    remote) stub grep "[[ \$* == \"-vE ^[[:space:]]*(#|\$) /etc/nix/machines\" ]] || exit 60; echo \"$m\"; [[ \${MULTIPLE:-0} != 1 ]] || echo second-machine" ;;
    both)   stub grep "case \"\$*\" in '-qvE ^[[:space:]]*(#|\$) /etc/nix/machines') exit 0 ;; '-vE ^[[:space:]]*(#|\$) /etc/nix/machines') echo \"$m\" ;; *) exit 60 ;; esac" ;;
  esac
}

stub_nix_store() {
  local realise='[[ $3 != --realise ]] || { [[ $* == "--store daemon --realise $OUT --add-root $PWD/result --indirect" ]] || exit 70; ln -sfn "$OUT" "$6"; exit; }'
  if [[ $1 == os ]]; then
    stub nix-store "$realise"'
echo valid >> "$FIXTURE/events"; [[ $* == "--store daemon --check-validity $OUT" && ${INVALID:-0} == 0 ]]'
  else
    stub nix-store "$realise"'
case "$1 ${2:-}" in
  "-qR "*) [[ ${DENIED:-0} != 1 ]] || echo "$ASSET.drv"; exit 0 ;;
  "-q --outputs") [[ $3 == "$ASSET.drv" ]] && echo "$ASSET"; exit 0 ;;
  "--check-validity "*) exit 1 ;;
esac
[[ $1 == --store && $2 == daemon && $3 == --check-validity ]] || exit 66
case "$4" in "$DRV") [[ ${MISSING_DRV:-0} == 0 ]] ;; "$OUT") [[ -f "$FIXTURE/valid" ]] ;; *) exit 67 ;; esac'
  fi
}

stub_nh() {
  local lock='exec {contender}<"$FIXTURE/profiles"; flock -n "$contender" && { echo "Activation escaped host lock" >&2; exit 68; }'
  if [[ $1 == os ]]; then
    stub nh "$lock"'
echo "nh $2" >> "$FIXTURE/events"
[[ $1 == os && ( $2 == switch || $2 == boot ) && $3 == "$OUT" ]] || exit 67
echo "${*:4}" > "$FIXTURE/nh-flags"
[[ -z ${NH_BARRIER:-} ]] || { echo "$3" > "$NH_BARRIER"; read -r < "$NH_BARRIER.release"; }
printf "> Building NixOS configuration\n"
if [[ ${TTY_PROMPT:-0} == 1 ]]; then
  printf "fixture authentication: " >/dev/tty; read -r r </dev/tty
  [[ $r == fixture-response ]] || exit 81; printf "\nfixture authentication complete\n" >/dev/tty
fi
printf "%s\n" "PATHS: 1 -> 2 (+1, -0)" "Starting [systemd-run] $OUT/bin/switch-to-configuration test..." \
  "Started [systemd-run] $OUT/bin/switch-to-configuration test." "Checking switch inhibitors... done" \
  "setting up /etc..." "restarting the following units: example.service" \
  "nixos-rebuild-switch-to-configuration.service: Deactivated successfully." \
  "nixos-rebuild-switch-to-configuration.service: Consumed 192ms CPU time over 1.528s wall clock time, 13.7M memory peak, 2.2M read from disk, 52K written to disk."
echo "warning: fixture warning" >&2
[[ ${FAIL_NH:-0} != 1 ]] || { echo "error: fixture activation failed" >&2; exit 42; }'
  else
    stub nh "$lock"'
echo nh >> "$FIXTURE/events"
[[ $* == "os switch $OUT --no-rom --offline${CURRENT_SAME:+ --diff never}" ]] || exit 99
[[ ${CURRENT_SAME:-0} == 1 ]] || echo "PATHS: 1 -> 2 (+1, -0)"
printf "> Building NixOS configuration\n> Activating configuration\nStarting [systemd-run] %s/bin/switch-to-configuration test...\nrestarting the following user units: nixos-activation.service\n> Adding configuration to bootloader\n" "$OUT"'
  fi
}

stub_iets() {
  if [[ $1 == os ]]; then
    stub iets 'link=${@: -2:1}; echo iets >> "$FIXTURE/events"
fmt="bar${EXPECT_IMPURE:+ --impure}"; [[ ${NIXFILES_VERBOSE:-0} != 1 ]] || fmt="bar --timings"
[[ -z ${NIXFILES_UI_FD:-} ]] || fmt="internal-json${EXPECT_IMPURE:+ --impure}"
[[ $* == "build --builder daemon --log-format $fmt --out-link $link $TARGET" ]] || exit 61
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 62
[[ -z ${BARRIER:-} ]] || { echo "$link" > "$BARRIER"; read -r < "$BARRIER.release"; }
[[ -z ${BUILD_DELAY:-} ]] || sleep "$BUILD_DELAY"
ln -sfn "$OUT" "$link"; echo "${WRONG_OUT:-$OUT}"'
  else
    stub iets 'echo instantiate >> "$FIXTURE/events"
fmt=${NIXFILES_UI_FD:+internal-json}; fmt=${fmt:-bar}; impure=; [[ ${EXPECT_IMPURE:-} != iets ]] || impure="--impure "
[[ $* == "eval-jobs --flake --max-memory-size 0 --eval-store daemon --log-format $fmt ${impure}.#"* ]] || exit 64
[[ ${JOB_ERROR:-0} != 1 ]] || { echo "{\"error\":\"fixture failure\"}"; exit 0; }
printf "{\"attr\":\"\",\"drvPath\":\"%s\"}\n" "$DRV"; [[ ${EXTRA_JOB:-0} != 1 ]] || echo "{}"'
  fi
}

stub_nix() {
  if [[ $1 == os ]]; then
    stub nix 'if [[ $1 == shell ]]; then
  echo bootstrap >> "$FIXTURE/events"
  [[ $* == "shell --no-update-lock-file --no-write-lock-file --log-format bar-with-logs --impure .#operator-rom --command bash modules/ops/system/os.sh switch iets --impure" && ${NIXFILES_ROM_BOOTSTRAP:-0} == 1 ]] || exit 63
  export PATH="$BOOTSTRAP_FULL_PATH"; exec "${@: -5}"
fi
link=${@: -2:1}; echo nix >> "$FIXTURE/events"; fmt=${NIXFILES_UI_FD:+internal-json}; fmt=${fmt:-bar}
[[ $* == "build --store daemon --log-format $fmt --no-update-lock-file --no-write-lock-file ${EXPECT_IMPURE:+--impure }--print-out-paths --out-link $link $TARGET" ]] || exit 63
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 64; ln -sfn "$OUT" "$link"; echo "${WRONG_OUT:-$OUT}"'
  else
    stub nix 'case "$1 $2" in
  "derivation show")
    [[ $3 != "$ASSET.drv" ]] || { printf "{\"derivations\":{\"%s.drv\":{\"outputs\":{\"out\":{\"method\":\"flat\",\"hash\":\"sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\"}},\"name\":\"asset\",\"env\":{\"out\":\"%s\"},\"structuredAttrs\":{\"urls\":[\"https://github.com/org/repo/releases/download/v1/asset\"]}}}}\n" "${ASSET##*/}" "$ASSET"; exit 0; }
    echo plan >> "$FIXTURE/events"
    [[ $* == *"--store daemon --no-update-lock-file --no-write-lock-file"* ]] || exit 61
    if [[ ${EXPECT_IMPURE:-} == nix ]]; then [[ $* == *"--no-write-lock-file --impure $TARGET" ]] || exit 61
    else [[ " $* " != *" --impure "* ]] || exit 61; fi
    [[ -z ${KERNEL:-} ]] || { printf "{\"derivations\":{\"%s\":{\"inputs\":{\"drvs\":{\"%s.drv\":{}}},\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\n" "${DRV##*/}" "${K##*/}" "${OUT##*/}"; exit 0; }
    [[ ${NO_OUTPUT:-0} != 1 ]] || { printf "{\"derivations\":{\"%s\":{\"outputs\":{}}}}\n" "${DRV##*/}"; exit 0; }
    printf "{\"derivations\":{\"%s\":{\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\n" "${DRV##*/}" "${OUT##*/}" ;;
  "store prefetch-file") echo fetch >> "$FIXTURE/events"; [[ $* == *"--name asset --expected-hash sha256-"* ]] || exit 82; printf "{\"storePath\":\"%s\"}\n" "${FETCHED:-$ASSET}" ;;
  "build --store") echo root >> "$FIXTURE/events"; [[ $* == *"--store daemon --offline --out-link"* && $* == *"$OUT"* && -f "$FIXTURE/valid" ]] || exit 62; ln -sfn "$OUT" "${@: -2:1}" ;;
  *) exit 63 ;;
esac'
  fi
}

stub_sudo() {
  if [[ $1 == os ]]; then
    stub sudo '[[ $* == "-- $FIXTURE/bin/nixos-rebuild switch --rollback" ]] || exit 70
exec {c}<"$FIXTURE/profiles"; flock -n "$c" && exit 71
echo rollback >> "$FIXTURE/events"; [[ -z ${FAIL_RECOVERY:-} ]] || exit 72
ln -sfn system-2-link "$FIXTURE/profiles/system"
[[ -n ${SKIP_ACTIVATION:-} ]] || ln -sfn "$FIXTURE/profiles/system-2-link" "$FIXTURE/current"'
  else
    stub sudo 'case "$*" in
  "-n -v") echo auth-check >> "$FIXTURE/events"; [[ ${AUTH_REQUIRED:-0} == 0 && ! -e "$FIXTURE/expired" ]]; exit $? ;;
  "-v") echo auth-prompt >> "$FIXTURE/events"; rm -f "$FIXTURE/expired"
    if [[ ${TTY_PROMPT:-0} == 1 ]]; then printf "remote authentication: " >&2; read -r r </dev/tty; [[ $r == fixture-response ]] || exit 74; printf "authentication accepted\n" >&2; fi
    [[ ${AUTH_FAIL:-0} == 0 ]]; exit $? ;;
esac
[[ $1 == -n && ! -e "$FIXTURE/expired" ]] || exit 77; shift
if [[ $1 == -- && $2 == */ssh && ${*: -2:1} == nixfiles-retain-neko5-v1 ]]; then
  [[ ${*: -1} == "$OUT" && $* == *"-i /root/.ssh/neko7-nixbuilder -- nixbuilder@neko7 "* ]] || exit 75
  echo retain >> "$FIXTURE/events"; exit "${RETAIN_STATUS:-0}"
elif [[ $1 == -- && $2 == */ssh && ${*: -1} == nixfiles-build-telemetry-v1 ]]; then
  [[ $* == *"-oStrictHostKeyChecking=yes"* && $* == *"-oIdentitiesOnly=yes"* && $* == *"-i /root/.ssh/neko7-nixbuilder -- nixbuilder@neko7 nixfiles-build-telemetry-v1" ]] || exit 75
  [[ ${TELEMETRY_FAIL:-0} != 1 ]] || exit 76
  printf "%s\n" "{\"version\":1,\"interface\":\"ens18\",\"monotonic_ns\":1000000000,\"rx_bytes\":0,\"tx_bytes\":0,\"cpu_busy\":0,\"cpu_total\":0}" "{\"version\":1,\"interface\":\"ens18\",\"monotonic_ns\":2000000000,\"rx_bytes\":62500000,\"tx_bytes\":1000000,\"cpu_busy\":40,\"cpu_total\":100}"
  exec sleep 60
fi
[[ $1 == -- && $2 == env && $3 == "NIX_SSHOPTS=-oBatchMode=yes -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes" && $4 == /run/current-system/sw/bin/nix ]] || exit 68
shift 4; fmt=${NIXFILES_UI_FD:+internal-json}; fmt=${fmt:-bar-with-logs}
peer="ssh-ng://nixbuilder@neko7?ssh-key=/root/.ssh/neko7-nixbuilder&compress=true&max-connections=4"
case "$1" in
  copy) [[ $* == "copy --to $peer $ASSET" ]] || exit 84; echo seed >> "$FIXTURE/events"; touch "$FIXTURE/seeded" ;;
  build)
    if [[ ${5:-} == local ]]; then
      echo import >> "$FIXTURE/events"
      [[ $# == 18 && $2 == --log-format && $3 == "$fmt" && $4 == --store && $6 == --max-jobs && $7 == 0 && $8 == --option && $9 == builders && -z ${10} && ${11} == --option && ${12} == narinfo-cache-negative-ttl && ${13} == 0 && ${14} == --option && ${15} == extra-substituters && ${16} == "$peer&priority=1000&trusted=true" && ${17} == --no-link && ${18} == "$OUT" ]] || exit 71
      [[ $fmt != internal-json ]] || { printf "%s\n" "@nix {\"action\":\"start\",\"id\":3,\"level\":3,\"parent\":0,\"text\":\"copying paths\",\"type\":103}" "@nix {\"action\":\"start\",\"id\":4,\"level\":3,\"parent\":3,\"text\":\"copying system\",\"type\":100,\"fields\":[\"/nix/store/22222222222222222222222222222222-system\",\"ssh-ng://neko7\",\"local://\"]}" "@nix {\"action\":\"result\",\"id\":3,\"type\":105,\"fields\":[1,2,1,0]}" >&2; sleep 1.3; printf "%s\n" "@nix {\"action\":\"stop\",\"id\":4}" "@nix {\"action\":\"stop\",\"id\":3}" >&2; }
      [[ ${FAIL_COPY:-0} == 0 ]] || exit 72; touch "$FIXTURE/valid"
    elif [[ ${10:-} == "$K.drv^out,modules" && $5 == "$peer" ]]; then
      echo kernel >> "$FIXTURE/events"; [[ ${EXPIRE_AFTER_KERNEL:-0} != 1 ]] || touch "$FIXTURE/expired"; echo "$K"
    else
      echo remote >> "$FIXTURE/events"
      [[ $# == 10 && $2 == --log-format && $3 == "$fmt" && $4 == --store && $5 == "$peer" && $6 == --eval-store && $7 == daemon && $8 == --no-link && $9 == --print-out-paths && ${10} == "$DRV^out" ]] || exit 69
      [[ $fmt != internal-json ]] || { printf "%s\n" "@nix {\"action\":\"start\",\"id\":1,\"level\":3,\"parent\":0,\"text\":\"\",\"type\":104}" "@nix {\"action\":\"start\",\"id\":2,\"level\":3,\"parent\":1,\"text\":\"building ffmpeg\",\"type\":105,\"fields\":[\"/nix/store/11111111111111111111111111111111-ffmpeg.drv\",\"neko7\",1,1]}" "@nix {\"action\":\"result\",\"id\":1,\"type\":105,\"fields\":[3,4,1,0]}" "@nix {\"action\":\"start\",\"level\":4,\"id\":51,\"parent\":1,\"type\":101,\"text\":\"downloading https://cache.example/nar/fixture\",\"fields\":[\"https://cache.example/nar/fixture\"]}" "@nix {\"action\":\"result\",\"id\":51,\"type\":105,\"fields\":[31250000,31250000,0,0]}" >&2; sleep 1.3; printf "%s\n" "@nix {\"action\":\"stop\",\"id\":51}" "@nix {\"action\":\"stop\",\"id\":2}" "@nix {\"action\":\"stop\",\"id\":1}" >&2; }
      [[ ${DENIED:-0} != 1 || -e $FIXTURE/seeded ]] || { printf "@nix {\"action\":\"start\",\"type\":105,\"id\":5,\"fields\":[\"%s.drv\"]}\n" "$ASSET" >&2; echo "@nix {\"action\":\"result\",\"id\":5,\"fields\":[\"curl: (22) The requested URL returned error: 403\"]}" >&2; exit 70; }
      [[ ${FAIL_REMOTE:-0} == 0 ]] || exit 70; printf "%s\n" "${WRONG_OUT:-$OUT}"
    fi ;;
  *) exit 73 ;;
esac'
  fi
}
