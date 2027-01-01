{
  ref,
  home,
  system,
}: let
  harness = builtins.getFlake ref;
  pkgs = harness.inputs.nixpkgs.legacyPackages.${system};
  bootstrap = harness.packages.${system}.default;
  manager = harness.lib.mkLauncher {
    inherit pkgs bootstrap;
    homeDirectory = home;
  };
in
  pkgs.runCommand "harness-manager" {
    checks = harness.checks.${system}.unit-tests;
  } "
    mkdir -p $out
    ln -s ${manager}/bin $out/bin
    ln -s ${bootstrap} $out/initial
  "
