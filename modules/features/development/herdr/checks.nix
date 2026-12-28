{
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      herdr-clipboard =
        pkgs.runCommand "herdr-clipboard" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils];
        } ''
          python3 ${./.}/test-clipboard.py
          touch "$out"
        '';
    };
  };
}
