{self, ...}: {
  flake.modules.nixos.neko7-workload-profiles = {
    config,
    lib,
    ...
  }: let
    home = config.home-manager.users.tenzyu;
    profiles = "${home.xdg.stateHome}/nix/profiles";
  in {
    config = lib.mkIf config.local.features.neko7-workload-profiles.enable {
      # Admission only, not a deployment script. An unseeded profile must
      # never silently replace the working user service during host activation.
      system.preSwitchChecks.neko7-workload-profiles = ''
        ${lib.optionalString home.local.features.t3code-neko7.enable ''
          if ! test -L ${lib.escapeShellArg home.local.t3code.profile} ||
             ! test -x ${lib.escapeShellArg "${home.local.t3code.profile}/bin/t3"}; then
            echo "Seed the T3 runtime profile as the service user before activation." >&2
            exit 1
          fi
        ''}
        ${lib.optionalString home.local.features.splitcast-production-profile.enable ''
          if ! test -L ${lib.escapeShellArg "${profiles}/splitcast-production"} ||
             ! test -r ${lib.escapeShellArg "${profiles}/splitcast-production/share/systemd/user/splitcast-production.service"} ||
             ! test -r ${lib.escapeShellArg "${profiles}/splitcast-production/share/splitcast/production.toml"}; then
            echo "Seed the gated SplitCast production profile before activation." >&2
            exit 1
          fi
        ''}
        true
      '';
    };
  };

  perSystem = {
    lib,
    pkgs,
    frameworkBase,
    system,
    ...
  }: let
    # Test admission against the native adapter and both profile owners.
    neko7 =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules = {
              nixos = {inherit (self.modules.nixos) neko7-workload-profiles;};
              homeManager = {inherit (self.modules.homeManager) t3code-neko7 splitcast-production-profile;};
            };
            configurations.nixos.neko7.module = {
              local.features.neko7-workload-profiles.enable = true;
              system.stateVersion = self.nixosConfigurations.neko7.config.system.stateVersion;
            };
          }
        ];
      }).config.flake.nixosConfigurations.neko7;
    admission = t3: split: let
      host =
        (neko7.extendModules {
          modules = [
            {
              local.users.tenzyu.features.t3code-neko7.enable = lib.mkForce (!t3);
              home-manager.users.tenzyu = {
                xdg.stateHome = lib.mkForce "/fixture/state";
                local.features = {
                  t3code-neko7.enable = lib.mkForce t3;
                  splitcast-production-profile.enable = lib.mkForce split;
                };
              };
            }
          ];
        }).config;
    in
      pkgs.writeText "admission" host.system.preSwitchChecks.neko7-workload-profiles;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      workload-admission = pkgs.runCommand "workload-admission" {} ''
        profiles="$PWD/state/nix/profiles"
        mkdir -p "$profiles" t3/bin split/share/{systemd/user,splitcast}
        check() {
          sed "s|/fixture/state|$PWD/state|g" "$1" > check.sh
          status=0
          bash -eu check.sh || status=$?
          test "$status" = "$2"
        }
        check ${admission false false} 0
        check ${admission true false} 1
        ln -s "$PWD/t3" "$profiles/t3-runtime"
        touch t3/bin/t3
        check ${admission true false} 1
        chmod +x t3/bin/t3
        check ${admission true false} 0
        check ${admission true true} 1
        ln -s "$PWD/split" "$profiles/splitcast-production"
        touch split/share/systemd/user/splitcast-production.service
        check ${admission true true} 1
        touch split/share/splitcast/production.toml
        check ${admission true true} 0
        rm "$profiles/t3-runtime"
        check ${admission true true} 1
        check ${admission false true} 0
        touch "$out"
      '';
    };
  };
}
