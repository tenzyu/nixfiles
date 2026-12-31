{
  lib,
  kernel,
  kernelPkgs,
  policy,
  profile,
  mounts,
  codec,
  cache,
}:
kernel.overrideAttrs (old: let
  restoreSource = ''
    test "$PWD" = "$NIX_BUILD_TOP/source"
    mv -T "$PWD" "$kernelDevDir/source"
    cd "$kernelDevDir/source"
    make "''${makeFlags[@]}" outputmakefile
  '';
  original = old.passthru.configfile;
  required = kernelPkgs.writeText "neko5.modules" (lib.concatLines policy.modules);
  filtered = original.overrideAttrs (_: {
    LSMOD = required;
    LMC_KEEP = policy.keepWithout [];
    buildPhase = ''
      export buildRoot=build
      install -Dm600 ${original} "$buildRoot/.config"
      export LSMOD LMC_KEEP
      # localmodconfig uses interactive oldconfig. Feed the same
      # streamline pass to olddefconfig for unattended builds.
      export ARCH="$kernelArch" SRCARCH=x86
      # streamline_config walks Perl hashes when choosing reverse
      # dependencies. Vary only LMC_KEEP between cost measurements.
      (cd "$buildRoot" && PERL_HASH_SEED=0 PERL_PERTURB_KEYS=0 \
        perl ../scripts/kconfig/streamline_config.pl --localmodconfig .. Kconfig > .config.next)
      mv "$buildRoot/.config.next" "$buildRoot/.config"
      scripts/config --file "$buildRoot/.config" ${lib.concatMapStringsSep " " (sym: "-m ${sym}") policy.selectors}
      make "''${makeFlags[@]}" O="$buildRoot" ARCH="$kernelArch" olddefconfig
      grep -qx CONFIG_HZ=1000 "$buildRoot/.config" || exit 1
      failed=0
      for symbol in ${lib.escapeShellArgs policy.symbols}; do
        grep -Eq "^CONFIG_$symbol=[ym]$" "$buildRoot/.config" || {
          echo "Missing neko5 kernel capability: $symbol" >&2
          failed=1
        }
      done
      test "$failed" = 0
    '';
  });
  preUnpackWith = {
    sharedDir,
    manualDir,
    seedSource,
  }:
    ''
      # SSH-NG ignores client SetOptions. Limit only this Kbuild on
      # large builders. Keep the smaller CI allocation intact.
      if (( NIX_BUILD_CORES != 2 && $(nproc) >= ${toString mounts.cores} )); then
        export NIX_BUILD_CORES=${toString mounts.cores}
      fi
      export CCACHE_DIR="$TMPDIR/ccache" CCACHE_MAXSIZE=2G
      kernelShared=${sharedDir}
      kernelManual=${manualDir}
      source ${./generation.sh} "$TMPDIR/objects" \
        ${seedSource} ${codec}
      echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
    ''
    + old.preUnpack
    + ''
      # Keep the changing dev output hash out of Kbuild's absolute include paths.
      kernelDevDir=$PWD
      cd "$NIX_BUILD_TOP"
    '';
  # The stock builder embeds its configfile in the configure phase.
  configureWith = configfile: let
    phase = builtins.replaceStrings [(toString original)] [(toString configfile)] old.configurePhase;
  in
    assert lib.assertMsg (phase != old.configurePhase) "Kernel builder no longer links the selected config"; phase;
in {
  outputs = old.outputs ++ ["kcache"];
  makeFlags =
    map (
      flag:
        if lib.hasPrefix "CC=" flag
        then "CC=${lib.getExe kernelPkgs.ccache} ${lib.removePrefix "CC=" flag}"
        else flag
    )
    old.makeFlags;
  preUnpack = preUnpackWith cache;
  postBuild =
    (old.postBuild or "")
    + ''
      ${lib.getExe kernelPkgs.ccache} --show-stats
      if [[ -n $kernelShared ]]; then
        ${codec} export "$CCACHE_DIR" "$kcache" "$kernelShared" "$kernelSeed"
      else
        ${codec} pack "$TMPDIR/objects" "$kcache"
      fi
    '';
  passthru =
    old.passthru
    // {
      configfile = filtered;
      unfiltered = original;
      requirements = required;
      inherit restoreSource profile preUnpackWith configureWith;
      inherit (policy) probes keepWithout runtimeModules;
    };
  configurePhase = configureWith filtered;
  postInstall =
    restoreSource
    + old.postInstall
    + ''
      ${kernelPkgs.python3}/bin/python3 ${./inventory.py} \
        --compare "$modules/lib/modules/${old.passthru.modDirVersion}" ${required}
    '';
  outputChecks.kcache.allowedReferences = [];
})
