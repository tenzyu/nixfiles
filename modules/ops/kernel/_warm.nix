# A fresh build directory and private ccache, with one immutable remote snapshot.
{
  reference,
  run,
  trace ? false,
  incremental ? false,
}: let
  host = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5;
  k = host.config.boot.kernelPackages.kernel;
  pkgs = host.pkgs.stable;
  mounts = import ./_cache.nix;
  python = "${pkgs.python3}/bin/python3";
  ccache = "${pkgs.ccache}/bin/ccache";
  replay = k.overrideAttrs (old:
    {
      outputs = old.outputs ++ ["report"];
      allowSubstitutes = false;
      preferLocalBuild = true;
      warmRun = run;
      preUnpack =
        ''
          ${python} ${./seed.py} promote ${k.kcache} "$TMPDIR/snapshot"
          ${pkgs.lib.optionalString trace ''export CCACHE_LOGFILE="$TMPDIR/ccache.log"''}
        ''
        + builtins.replaceStrings
        [mounts.shared mounts.manual mounts.wire]
        [''"$TMPDIR/snapshot"'' "/empty" (toString k.kcache)]
        old.preUnpack
        + ''
          test "$CCACHE_REMOTE_STORAGE" = "file://$TMPDIR/snapshot/raw|read-only"
          test "$NIX_BUILD_CORES" = ${toString mounts.cores}
        '';
    }
    // (
      if incremental
      then {
        postPatch =
          (old.postPatch or "")
          + ''
            ${python} ${./incremental.py} --instrument
          '';
        # Let stdenv assemble the same parallel make command as the warm replay.
        preBuild =
          (old.preBuild or "")
          + ''
            mkdir -p "$report" "$out" "$modules" "$kcache"
            make() {
              # CPython can export LC_CTYPE=C.UTF-8 before main, invalidating ccache keys.
              PYTHONCOERCECLOCALE=0 KBUILD_PARENT_CTYPE="''${LC_CTYPE-}" \
                ${python} ${./incremental.py} "${ccache}" "${reference}" \
                  "''${makeFlags[@]}" --build "$@" > "$report/result.json"
            }
          '';
        postBuild = "unset -f make";
        installPhase = "true";
        dontFixup = true;
      }
      else {
        preBuild =
          ''
            warmStart=$EPOCHREALTIME
          ''
          + (old.preBuild or "");
        postBuild =
          ''
            warmCompiled=$EPOCHREALTIME
            unset CCACHE_LOGFILE
          ''
          + old.postBuild
          + ''
            warmPacked=$EPOCHREALTIME
            cmp "$buildRoot/.config" ${k.configfile}
            ${ccache} --print-stats > "$TMPDIR/counters"
          '';
        postFixup =
          (old.postFixup or "")
          + ''
            cmp "$out/bzImage" ${k.out}/bzImage
            cmp "$out/System.map" ${k.out}/System.map
            mkdir -p "$report"
            ${python} ${./warm.py} "$TMPDIR" "${ccache}" "$modules" ${k.modules} \
              "$warmStart" "$warmCompiled" "$warmPacked" > "$report/result.json"
          '';
      }
    ));
in
  assert k.drvPath == reference && run != "";
    replay.report
