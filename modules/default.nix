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
    in
      if lib.hasPrefix "_" name && (owner == "" || lib.hasPrefix "_" owner || entries."${owner}.nix" or null != "regular")
      then throw "Private directory ${toString dir}/${name} requires a public sibling ${owner}.nix"
      else checkOwners (dir + "/${name}");
  in
    builtins.all check (builtins.attrNames directories);

  integration = ".*/integrations/.*";
in {
  # Nix merges list options in module order. Load integrations after their features.
  imports = assert checkOwners ./.; [
    (import-tree (lib.mapAttrsToList hostEntry (builtins.readDir ./hosts)))
    (import-tree [./framework ./checks ./workloads])
    (import-tree.matchNot integration ./features)
    (import-tree.match integration ./features)
  ];
}
