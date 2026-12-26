{lib, ...}: let
  root = ../../modules;
  hosts = root + "/hosts";
  entries = path: builtins.attrNames (builtins.readDir path);
  unexpected = host: let
    dir = hosts + "/${host}";
    files = lib.filterAttrs (_: type: type != "directory") (builtins.readDir dir);
  in
    map (name: "${host}/${name}") (builtins.attrNames (removeAttrs files ["configuration.nix" "hardware-configuration.nix"]));
in {
  testHostRootContainsOnlyEntryAndHardware = {
    expr = lib.concatMap unexpected (entries hosts);
    expected = [];
  };
  testPrivateInputsHaveNamedOwners = {
    expr = builtins.filter (path: lib.hasInfix "/_internal/" (toString path)) (lib.filesystem.listFilesRecursive root);
    expected = [];
  };
}
