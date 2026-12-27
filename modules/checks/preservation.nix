{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (self.nixosConfigurations) neko5;
    claims = host: builtins.fromJSON host.config.environment.etc."preservation.json".text;
    probe = enabled:
      neko5.extendModules {
        modules = [
          {
            preservation.preserveAt.fixture = lib.mkIf enabled {
              persistentStoragePath = "/persist";
              directories = ["/var/lib/fixture"];
              files = [
                {
                  file = "/etc/fixture";
                  inInitrd = true;
                }
              ];
            };
          }
        ];
      };
    added = lib.filter (item: item.owner == "fixture") (claims (probe true));
  in
    lib.mkIf (system == "x86_64-linux") {
      checks.preservation =
        assert claims (probe false) == claims neko5;
        assert lib.sort builtins.lessThan (map (item: item.path) added) == ["/etc/fixture" "/var/lib/fixture"];
          pkgs.runCommand "preservation" {} ''
            cp ${../../tools/operator/persist.py} persist.py
            cp ${../../tools/operator/test-persist.py} test-persist.py
            ${pkgs.python3}/bin/python3 test-persist.py > "$out"
          '';
    };
}
