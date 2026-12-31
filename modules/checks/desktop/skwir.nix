{
  perSystem = {
    desktopFixture,
    lib,
    system,
    ...
  }: let
    inherit (desktopFixture) package;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      skwir-version = let
        lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
        source = lock.nodes.${lock.nodes.${lock.root}.inputs.skwir};
      in
        source.original.ref == "v${(package "skwir").version}";
    };
  };
}
