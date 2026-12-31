{
  inputs,
  lib,
  ...
}: let
  inherit (inputs) import-tree;
  checkOwners = dir: let
    entries = builtins.readDir dir;
    directories = lib.filterAttrs (_: type: type == "directory") entries;
    check = name: let
      owner = lib.removePrefix "_" name;
      hasOwner =
        entries."${owner}.nix" or null
        == "regular"
        || entries."default.nix" or null == "regular";
    in
      if lib.hasPrefix "_" name && (owner == "" || lib.hasPrefix "_" owner || !hasOwner)
      then throw "Private directory ${toString dir}/${name} requires a public sibling ${owner}.nix or default.nix"
      else checkOwners (dir + "/${name}");
  in
    builtins.all check (builtins.attrNames directories);
in {
  imports = assert builtins.all checkOwners [./framework ./checks ./workloads ./ops ./features]; [
    (import ./framework/_configurations/hosts.nix {
      inherit lib;
      root = ./hosts;
      legacy = ["neko5" "neko7"];
    })
    (import-tree [./framework ./checks ./workloads ./ops ./features])
  ];
}
