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
    };
  };
}
