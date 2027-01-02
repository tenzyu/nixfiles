{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    production = self.nixosConfigurations.neko7.config;
    profile = production.local.profiles.tenzyu;
    services = profile.systemd.user.services;
    commands = services.t3code-neko7.Service.ExecStart;
    incus = production.virtualisation.incus;
    # Reference just the host .drv as data. Nix checks its transitive
    # requisites without realising the host or any workload outputs.
    generation =
      pkgs.runCommand "workload-decoupling" {
        disallowedRequisites =
          map (name: builtins.unsafeDiscardStringContext config.packages.${name}.drvPath)
          (lib.attrNames config.checks.workload-images.artifacts);
      } ''
        ln -s ${builtins.unsafeDiscardOutputDependency production.system.build.toplevel.drvPath} "$out"
      '';

    frameworkBase = config.frameworkTesting.frameworkBase;
    neko7 =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules = {
              user = {inherit (self.modules.user) t3code-neko7 splitcast-production-profile;};
            };
            configurations.nixos.neko7.module = {
              imports = [../../hosts/neko7/system/workload-admission.nix];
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
      pkgs.writeText "admission" host.system.preSwitchChecks."${host.networking.hostName}-workload-profiles";
  in {
    hostContractsByHost.neko7 = lib.optionalAttrs (system == "x86_64-linux") {
      kernel-producer = let
        inherit (production.systemd) services paths;
        worker = services.neko5-kernel;
        queue = worker.environment.KERNEL_QUEUE;
      in
        worker.wantedBy == []
        && !worker.restartIfChanged
        && worker.serviceConfig.Type == "exec"
        && worker.serviceConfig.RuntimeMaxSec == "4h"
        && !(worker.serviceConfig.RemainAfterExit or false)
        && paths.neko5-kernel.wantedBy == ["multi-user.target"]
        && paths.neko5-kernel.pathConfig.PathExistsGlob == "${queue}/pending*"
        && services.neko5-kernel-notify.wantedBy == ["multi-user.target"]
        && lib.hasSuffix "mkdir -p ${queue}/pending" services.neko5-kernel-notify.serviceConfig.ExecStart
        && lib.hasSuffix " ${queue}" services."neko5-kernel-hook@".serviceConfig.ExecStart;
      minecraft-profile = production.containers.neko7-mc.path == "/nix/var/nix/profiles/system";
      t3-runtime-profile =
        builtins.isList commands
        && commands != []
        && lib.all (cmd: builtins.isString cmd && lib.hasInfix "/nix/profiles/t3-runtime/bin/t3" cmd) commands;
      splitcast-profile =
        profile.local.features.splitcast-production-profile.enable
        && !(services ? splitcast-production)
        && !(services ? splitcast-capture);
      workload-admission =
        production.system.preSwitchChecks ? minecraft-workload-profile
        && production.system.preSwitchChecks ? neko7-workload-profiles;
      tailnet-ingress =
        production.local.features.tailnet-ingress.enable
        && production.networking.nat.forwardPorts == []
        && production.networking.nftables.tables.tailnet_ingress.family == "inet";
      incus-package =
        incus.enable && incus.package.version != "" && lib.hasSuffix ".drv" incus.package.drvPath;
      incus-lab = let
        labs = lib.filter (project: project.name == "lab") incus.preseed.projects;
      in
        map (project: project.config.restricted) labs == ["true"];
      incus-privileges =
        lib.intersectLists ["incus" "incus-admin"] production.users.users.tenzyu.extraGroups == [];
    };

    relayChecks.workload-decoupling = {
      host = "neko7";
      # Inspecting the production .drv pulls the full desktop graph into requisites.
      tier = "t2";
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      # Keep the host's derivation graph out of the aggregate output closure.
      workload-decoupling = pkgs.runCommand "workload-decoupling-check" {} ''
        test -L ${generation}
        touch "$out"
      '';

      retain-neko5 =
        pkgs.runCommand "retain-neko5" {
          nativeBuildInputs = [pkgs.nix pkgs.jq];
        } ''
          bash ${./_neko7-contracts/test-retain-neko5.sh} ${../../ops/system/retain-neko5.sh}
          touch "$out"
        '';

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
