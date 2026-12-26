{self, ...}: {
  perSystem = {
    inputs',
    lib,
    pkgs,
    system,
    ...
  }: {
    formatter = inputs'.nixpkgs.legacyPackages.alejandra;
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      formatting =
        pkgs.runCommand "check-nix-formatting" {
          nativeBuildInputs = [inputs'.nixpkgs.legacyPackages.alejandra];
        } ''
          alejandra --check ${self}
          touch "$out"
        '';
    };
  };
}
