{
  lib,
  root,
  legacy ? [],
}: let
  entries =
    if builtins.pathExists root
    then builtins.readDir root
    else {};
  fragments = dir:
    lib.mapAttrsToList (name: _: dir + "/${name}") (
      lib.filterAttrs (name: kind:
        kind == "regular" && lib.hasSuffix ".nix" name && !lib.hasPrefix "_" name)
      (
        if builtins.pathExists dir
        then builtins.readDir dir
        else {}
      )
    );
  readHost = name: type: let
    dir = root + "/${name}";
    files = builtins.readDir dir;
    configuration = dir + "/configuration.nix";
    oldLayout = builtins.elem name legacy;
    validEntry = file: kind:
      if oldLayout
      then kind == "directory" || builtins.elem file ["configuration.nix" "hardware-configuration.nix"]
      else if lib.hasPrefix "_" file
      then kind == "regular" || kind == "directory"
      else if builtins.elem file ["system" "home"]
      then kind == "directory"
      else kind == "regular" && builtins.elem file ["configuration.nix" "hardware-configuration.nix" "meta.nix"];
    extra = lib.filterAttrs (file: kind: !validEntry file kind) files;
  in
    if type != "directory"
    then throw "Expected a host directory at hosts/${name}"
    else if files."configuration.nix" or null != "regular"
    then throw "Expected a regular hosts/${name}/configuration.nix"
    else if extra != {}
    then throw "Unexpected host entry hosts/${name}/${builtins.head (builtins.attrNames extra)}"
    else {
      meta =
        if oldLayout
        then configuration
        else if files ? "meta.nix"
        then dir + "/meta.nix"
        else null;
      module.imports =
        [configuration]
        ++ lib.optional (files ? "hardware-configuration.nix") (dir + "/hardware-configuration.nix")
        ++ fragments (dir + "/system");
      homeModules = fragments (dir + "/home");
    };
  hosts = lib.mapAttrs readHost entries;
in {
  imports = lib.concatMap (host: lib.optional (host.meta != null) host.meta) (builtins.attrValues hosts);
  configurations.nixos = lib.mapAttrs (_: host: removeAttrs host ["meta"]) (removeAttrs hosts legacy);
}
