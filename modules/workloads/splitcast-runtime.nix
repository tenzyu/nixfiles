{self, ...}: {
  perSystem = {
    pkgs,
    system,
    lib,
    ...
  }: {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-splitcast-runtime = let
        runtime = self.lib.splitcastRuntime pkgs {
          role = "production";
          homeDirectory = "/home/tenzyu";
          rustCandidate = false;
          settings.peer.ssh_host = "neko5";
        };
      in
        pkgs.runCommand "neko7-splitcast-runtime" {} ''
          mkdir -p "$out/share/systemd/user" "$out/share/splitcast"
          ln -s ${runtime.package}/bin "$out/bin"
          ln -s ${runtime.unitFile} \
            "$out/share/systemd/user/splitcast-production.service"
          ln -s ${runtime.generated} \
            "$out/share/splitcast/production.toml"
        '';
    };
  };
}
