{config, self, ...}: let
  links = config.networking.hosts.neko7.links;
in {
  perSystem = {pkgs, lib, system, ...}: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      game-server-cli = let
        game = lib.findFirst (pkg: lib.getName pkg == "game")
          (throw "game CLI is not installed on neko7")
          self.nixosConfigurations.neko7.config.environment.systemPackages;
      in pkgs.runCommand "game-cli-admission" {nativeBuildInputs = [game pkgs.gnugrep];} ''
        game status ark | grep -F 'disabled in configuration'
        game status rust | grep -F 'disabled in configuration'
        for action in start stop restart update backup exec; do
          status=0
          game "$action" ark >output 2>&1 || status=$?
          test "$status" = 64
          grep -F 'Denied: ark is disabled in configuration' output
        done
        status=0
        game start >output 2>&1 || status=$?
        test "$status" = 2
        grep -F 'Unknown game:' output
        touch "$out"
      '';
    };
  };

  flake.modules.nixos.game-server-tools = {
    config,
    lib,
    pkgs,
    ...
  }: let
    layout = import ./container-model/service-layout.lib.nix {inherit lib;};
    specs = import ./container-model/specs.lib.nix links;
    steamGames = removeAttrs specs ["minecraft"];
    shellMap = name: values: ''
      declare -A ${name}=(
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (key: value:
        "  [${lib.escapeShellArg key}]=${lib.escapeShellArg value}"
      ) values)}
      )
    '';
    steamOperations = lib.mapAttrs (_: layout.mkGameOperation) steamGames;
    admitted = lib.mapAttrs (_: spec:
      if builtins.hasAttr spec.containerName config.containers then "1" else "0"
    ) specs;
    minecraft = config.local.gameOperations.minecraft or null;
    minecraftOperator = pkgs.callPackage ./minecraft-backup/operator.package.nix {policy = minecraft;};
  in {
    config = lib.mkIf config.local.features.game-server-tools.enable {
      environment.shellAliases.g = "game";
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "game";
          runtimeInputs = with pkgs; [bash coreutils gnugrep gnutar gzip sudo systemd];
          text = ''
            game_names=(${lib.escapeShellArgs (lib.attrNames specs)})
            readonly minecraft_operator=${lib.escapeShellArg (if minecraft == null then "" else "${minecraftOperator}/bin/minecraft-operator")}
            readonly operator_sudo=${lib.escapeShellArg "${config.security.wrapperDir}/sudo"}
          ''
          + shellMap "admitted" admitted
          + shellMap "data" (lib.mapAttrs (_: operation: operation.sourceDir) steamOperations)
          + shellMap "backups" (lib.mapAttrs (_: operation: operation.backupsDir) steamOperations)
          + shellMap "service" (lib.mapAttrs (_: spec: spec.guestService) specs)
          + shellMap "update_service" (lib.mapAttrs (_: spec: "${spec.guestService}-update") steamGames)
          + shellMap "nodes" (lib.mapAttrs (_: spec: spec.containerName) specs)
          + shellMap "archive_users" (lib.mapAttrs (_: spec: spec.user) steamGames)
          + builtins.readFile ./operator/game.sh;
        })
      ];
    };
  };
}
