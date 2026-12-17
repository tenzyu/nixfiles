# A fresh build directory and private ccache, with one immutable remote snapshot.
{reference, run, trace ? false}: let
  host = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5;
  k = host.config.boot.kernelPackages.kernel;
  inherit (host) pkgs;
  mounts = import ./cache.nix;
  python = "${pkgs.python3}/bin/python3";
  ccache = "${pkgs.ccache}/bin/ccache";
  replay = k.overrideAttrs (old: {
    outputs = old.outputs ++ ["report"];
    allowSubstitutes = false;
    preferLocalBuild = true;
    warmRun = run;
    preUnpack = ''
      ${python} ${./seed.py} promote ${k.kcache} "$TMPDIR/snapshot"
      ${pkgs.lib.optionalString trace ''export CCACHE_LOGFILE="$TMPDIR/ccache.log"''}
    '' + builtins.replaceStrings
      [mounts.shared mounts.manual mounts.wire]
      [''"$TMPDIR/snapshot"'' "/empty" (toString k.kcache)]
      old.preUnpack + ''
      test "$CCACHE_REMOTE_STORAGE" = "file://$TMPDIR/snapshot/raw|read-only"
      test "$NIX_BUILD_CORES" = ${toString mounts.cores}
    '';
    preBuild = ''
      warmStart=$EPOCHREALTIME
    '' + (old.preBuild or "");
    postBuild = ''
      warmCompiled=$EPOCHREALTIME
      unset CCACHE_LOGFILE
    '' + old.postBuild + ''
      warmPacked=$EPOCHREALTIME
      cmp "$buildRoot/.config" ${k.configfile}
      ${ccache} --print-stats > "$TMPDIR/counters"
    '';
    postFixup = (old.postFixup or "") + ''
      cmp "$out/bzImage" ${k.out}/bzImage
      cmp "$out/System.map" ${k.out}/System.map
      mkdir -p "$report"
      ${python} ${./warm.py} "$TMPDIR" "${ccache}" "$modules" ${k.modules} \
        "$warmStart" "$warmCompiled" "$warmPacked" > "$report/result.json"
    '';
  });
in
  assert k.drvPath == reference && run != "";
  replay.report
