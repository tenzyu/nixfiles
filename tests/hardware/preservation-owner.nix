{
  host,
  lib,
  pkgs,
  owner,
  path,
}: let
  retained = enabled: let
    changed = host.extendModules {
      modules = [{local.features.${owner}.enable = lib.mkForce enabled;}];
    };
    claims = builtins.fromJSON changed.config.environment.etc."preservation.json".text;
  in
    builtins.elem {inherit owner path;} claims;
in
  assert lib.assertMsg (retained true && !(retained false)) "Unexpected Preservation claim for ${owner}: ${path}";
    pkgs.runCommand "${owner}-preservation" {} "touch $out"
