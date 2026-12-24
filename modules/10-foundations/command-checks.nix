{self, ...}: {
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: let
    inherit (self.nixosConfigurations) neko5 neko7;
    fzf =
      (neko5.extendModules {
        modules = [{home-manager.users.tenzyu.local.features.fzf.enable = lib.mkForce true;}];
      }).config.home-manager.users.tenzyu.programs.fzf;
    resolver = enabled:
      (neko5.extendModules {
        modules = [{local.features.nsncd-resolver-lifecycle.enable = lib.mkForce enabled;}];
      }).config.environment.etc."resolvconf.conf".text;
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
      fzf-search = pkgs.runCommand "fzf-search" {nativeBuildInputs = [pkgs.diffutils];} ''
        mkdir -p tree/.git tree/.hidden
        touch tree/.git/ignored tree/.hidden/inside tree/visible
        printf '%s\n' .hidden/ .hidden/inside visible > expected
        cd tree
        export LC_ALL=C
        ${fzf.defaultCommand} | sort > ../default
        ${fzf.fileWidget.command} | sort > ../files
        ${fzf.changeDirWidget.command} | sort > ../dirs
        diff -u ../expected ../default
        diff -u ../expected ../files
        diff -u <(echo .hidden/) ../dirs
        touch "$out"
      '';

      resolver-lifecycle = pkgs.runCommand "resolver-lifecycle" {} ''
        source ${pkgs.writeText "stock.conf" (resolver false)}
        test -n "$libc_restart"
        test "$libc_restart" != ':'
        source ${pkgs.writeText "selected.conf" (resolver true)}
        test "$libc_restart" = ':'
        test "''${libc:-YES}" != NO
        touch "$out"
      '';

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
