# Vary only directory retention. All production assertions still apply.
let
  host = (builtins.getFlake (builtins.getEnv "PWD")).nixosConfigurations.neko5;
  inherit (host.pkgs) lib;
  k = host.config.boot.kernelPackages.kernel;
  keys = builtins.attrNames (lib.filterAttrs (_: g: g ? keep) k.profile);
  compare = removed: let
    config = k.configfile.overrideAttrs (_: {LMC_KEEP = k.keepWithout removed;});
  in ''
    echo "${lib.concatStringsSep "+" removed} $(grep -c '=m$' ${config}) ${config}" >> "$out"
  '';
in
  host.pkgs.runCommand "neko5-kernel-cost" {} (''
      echo "baseline $(grep -c '=m$' ${k.configfile}) ${k.configfile}" > "$out"
    ''
    + lib.concatMapStrings (key: compare [key]) keys
    + compare keys)
