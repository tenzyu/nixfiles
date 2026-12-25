# Keep observations and NixOS requests independent of hardware policy.
{
  lib,
  profile,
  boot,
  observed,
}: let
  groups = builtins.attrValues profile;
  collect = key: lib.unique (lib.concatMap (group: group.${key} or []) groups);
  normalize = m:
    if m == "autofs"
    then "autofs4"
    else lib.replaceStrings ["-"] ["_"] m;
  selectors = collect "selectModules";
  validSymbol = name: builtins.match "[A-Za-z0-9_]+" name != null;
  validProbe = pair:
    builtins.isList pair
    && builtins.length pair == 2
    && builtins.all (v: builtins.isString v && v != "") pair;
  # streamline_config interpolates each colon-separated entry into a Perl regex.
  validPrefix = path: builtins.match "[a-zA-Z0-9_-]+(/[a-zA-Z0-9_-]+)*" path != null;
  valid = group:
    builtins.all (name:
      builtins.elem name [
        "modules"
        "symbols"
        "selectModules"
        "keep"
        "probes"
      ]) (builtins.attrNames group);
in
  assert lib.assertMsg (builtins.all valid groups) "Unknown kernel profile field";
  assert lib.assertMsg (builtins.all validPrefix (collect "keep")) "Invalid Kconfig prefix";
  assert lib.assertMsg (builtins.all validProbe (collect "probes")) "Expected AF_ALG type and algorithm";
  assert lib.assertMsg (builtins.all (m: validSymbol (normalize m)) (collect "modules")) "Invalid reserve module";
  assert lib.assertMsg (builtins.all validSymbol (selectors ++ collect "symbols")) "Invalid Kconfig symbol"; {
    inherit selectors;
    symbols = lib.unique (selectors ++ collect "symbols");
    keepWithout = removed:
      lib.concatStringsSep ":" (lib.unique (lib.concatMap
          (g: g.keep or []) (builtins.attrValues (builtins.removeAttrs profile removed))));
    probes = collect "probes";
    runtimeModules = lib.unique (map normalize boot.kernelModules);
    modules = lib.unique (map normalize (
      observed
      ++ boot.initrd.availableKernelModules
      ++ boot.initrd.kernelModules
      ++ collect "modules"
    ));
  }
