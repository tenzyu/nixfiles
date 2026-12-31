{self, ...}: {
  flake.modules.nixos.neko7-workload-profiles = {
    config,
    helpers,
    lib,
    ...
  }: let
    home = config.local.profiles.tenzyu;
    profiles = "${home.xdg.stateHome}/nix/profiles";
    enabled = feature: helpers.featureEnabled feature home.local.features;
  in {
    config = lib.mkIf config.local.features.neko7-workload-profiles.enable {
      system.preSwitchChecks.neko7-workload-profiles = ''
        ${lib.optionalString (enabled "t3code-neko7") ''
          if ! test -L ${lib.escapeShellArg home.local.t3code.profile} ||
             ! test -x ${lib.escapeShellArg "${home.local.t3code.profile}/bin/t3"}; then
            echo "Seed the T3 runtime profile as the service user before activation." >&2
            exit 1
          fi
        ''}
        ${lib.optionalString (enabled "splitcast-production-profile") ''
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
    neko7 =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules = {
              nixos = {inherit (self.modules.nixos) neko7-workload-profiles;};
              user = {inherit (self.modules.user) t3code-neko7 splitcast-production-profile;};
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
              local.profiles.tenzyu = {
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
        export HOME="$PWD/home" XDG_CACHE_HOME="$PWD/cache" XDG_CONFIG_HOME="$PWD/config"
        export XDG_DATA_HOME="$PWD/data" XDG_STATE_HOME="$PWD/state" XDG_RUNTIME_DIR="$PWD/runtime"
        export XDG_DATA_DIRS="$XDG_DATA_HOME" XDG_CONFIG_DIRS="$XDG_CONFIG_HOME"
        mkdir -m 700 "$XDG_RUNTIME_DIR"
        profiles="$XDG_STATE_HOME/nix/profiles"
        mkdir -p "$HOME" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$profiles" \
          t3/bin split/share/{systemd/user,splitcast}
        check() {
          sed "s|/fixture/state|$XDG_STATE_HOME|g" "$1" > check.sh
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
