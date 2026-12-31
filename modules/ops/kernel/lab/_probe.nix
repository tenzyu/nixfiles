# Diagnostic results contain preprocessed inputs. Do not publish them.
let
  k = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5.config.boot.kernelPackages.kernel;
  pkgs = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5.pkgs;
  previous = builtins.getEnv "PREVIOUS_CONFIG";
  mk = tag: prev: cfg:
    k.overrideAttrs (_: {
      probeTag = tag;
      configurePhase = k.configureWith cfg;
      preUnpack = let
        seedSource =
          if prev == null
          then "/empty"
          else prev.kcache;
      in
        pkgs.lib.optionalString (prev != null) ''
          ${pkgs.python3}/bin/python3 ${../seed.py} promote ${seedSource} "$TMPDIR/shared"
        ''
        + k.preUnpackWith {
          inherit seedSource;
          manualDir = "/empty";
          sharedDir =
            if prev == null
            then "/empty"
            else ''"$TMPDIR/shared"'';
        };
      buildPhase = ''
        export CCACHE_DEBUG=1 CCACHE_DEBUGDIR=$out/debug
        export CCACHE_LOGFILE=$out/log
        mkdir -p "$out" "$modules"
        make "''${makeFlags[@]}" -j6 mm/memfd.o mm/page_alloc.o mm/mprotect.o kernel/sched/alt_core.o
        cp "$buildRoot"/mm/{memfd,page_alloc,mprotect}.o "$buildRoot"/kernel/sched/alt_core.o "$out"
        runHook postBuild
        runHook postInstall
        test "$(readlink -f "$buildRoot/source")" = "$kernelDevDir/source"
        grep -F "$kernelDevDir/source/Makefile" "$buildRoot/Makefile"
        cd "$NIX_BUILD_TOP"
        rm -rf "$dev/lib"
      '';
      installPhase = "true";
      postInstall = k.restoreSource;
      dontFixup = true;
    });
  a = mk "a" null (
    if previous == ""
    then k.configfile
    else builtins.storePath previous
  );
  b = mk "b" a k.configfile;
  control = (mk "control" null k.configfile).overrideAttrs (old: {
    buildPhase =
      old.buildPhase
      + ''
        for obj in memfd page_alloc mprotect alt_core; do
          cmp "$out/$obj.o" "${b}/$obj.o" || exit 1
        done
        echo "control-matches"
      '';
  });
in [a b control]
