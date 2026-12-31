{
  inputs,
  self,
  ...
}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      iets-client = assert lib.all (host:
        host.config.local.features.iets.enable
        && lib.any (p: p.outPath == inputs.iets.packages.${system}.default.outPath)
        host.config.environment.systemPackages
        && host.config.nix.package.outPath == host.pkgs.nixVersions.stable.outPath)
      (lib.attrValues hosts);
        pkgs.runCommand "iets-client" {} "touch $out";

      # No daemon, store mutation, network or evaluator fallback in this test.
      iets-smoke =
        pkgs.runCommand "iets-evaluator-smoke" {
          nativeBuildInputs = [inputs.iets.packages.${system}.default pkgs.nix pkgs.diffutils];
        } ''
          export HOME="$TMPDIR/home" XDG_CACHE_HOME="$TMPDIR/cache"
          mkdir -p "$HOME" "$XDG_CACHE_HOME"
          expr='{ arithmetic = 6 * 7; toml = builtins.fromTOML "a = 5"; }'
          nix-instantiate --eval --strict --json -E "$expr" > native.json
          iets eval --readonly-mode --json --no-cache -E "$expr" > iets.json
          diff -u native.json iets.json
          mkdir fixture
          printf '%s\n' "{ outputs = { self }: { value = builtins.foldl' (a: b: a + b) 0 [1 2 3]; }; }" > fixture/flake.nix
          test "$(iets eval --readonly-mode --json --no-cache ./fixture#value)" = 6
          touch "$out"
        '';
    };
  };
}
