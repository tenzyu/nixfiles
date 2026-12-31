# Diagnostic results contain preprocessed inputs. Do not publish them.
let
  k = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5.config.boot.kernelPackages.kernel;
  mounts = import ./_cache.nix;
  pkgs = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5.pkgs;
  previous = builtins.getEnv "PREVIOUS_CONFIG";
  replace = from: to: phase: let
    result = builtins.replaceStrings [from] [to] phase;
  in
    assert from == to || result != phase; result;
  mk = tag: prev: cfg:
    k.overrideAttrs (old: {
      probeTag = tag;
      configurePhase = replace (toString k.configfile) (toString cfg) old.configurePhase;
      preUnpack = let
        seed =
          if prev == null
          then "/empty"
          else toString prev.kcache;
        phase = replace mounts.wire seed (replace mounts.manual "/empty" old.preUnpack);
      in
        replace mounts.shared (
          if prev == null
          then "/empty"
          else ''"$TMPDIR/shared"''
        )
        (pkgs.lib.optionalString (prev != null) ''
            ${pkgs.python3}/bin/python3 ${./seed.py} promote ${seed} "$TMPDIR/shared"
          ''
          + phase);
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
