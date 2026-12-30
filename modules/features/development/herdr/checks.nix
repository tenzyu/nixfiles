{
  perSystem = {
    pkgs,
    config,
    lib,
    system,
    ...
  }: let
    clipboard = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./test-clipboard.py ./integrations/herdr-wl-copy.sh];
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      herdr-clipboard =
        pkgs.runCommand "herdr-clipboard" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils];
        } ''
          export HOME="$TMPDIR" HERDR=${config.packages.herdr}/bin/herdr
          python3 ${clipboard}/test-clipboard.py
          touch "$out"
        '';
    };
  };
}
