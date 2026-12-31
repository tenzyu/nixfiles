{
  inputs,
  lib,
  ...
}: let
  inherit (inputs) import-tree;
  hostEntry = name: type: let
    dir = ./hosts + "/${name}";
    files = builtins.readDir dir;
    extra =
      lib.filterAttrs (file: kind:
        kind != "directory" && !(builtins.elem file ["configuration.nix" "hardware-configuration.nix"]))
      files;
  in
    if type != "directory"
    then throw "Expected a host directory at hosts/${name}"
    else if files."configuration.nix" or null != "regular"
    then throw "Expected a regular hosts/${name}/configuration.nix"
    else if extra != {}
    then throw "Unexpected host file hosts/${name}/${builtins.head (builtins.attrNames extra)}"
    else dir + "/configuration.nix";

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
  imports = assert checkOwners ./.; [
    (import-tree (lib.mapAttrsToList hostEntry (builtins.readDir ./hosts)))
    (import-tree [./framework ./checks ./workloads ./ops ./features])
  ];
}
