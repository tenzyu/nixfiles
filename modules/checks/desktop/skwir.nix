{
  perSystem = {
    config,
    lib,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) package;
  in {
    hostContractsByHost.neko5 = lib.optionalAttrs (system == "x86_64-linux") {
      skwir-version = let
        lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
        source = lock.nodes.${lock.nodes.${lock.root}.inputs.skwir};
      in
        source.original.ref == "v${(package "skwir").version}";
    };
  };
}
