{
  config,
  ...
}: let
  computeIdentity = config.local.compute.identity;
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork) links;
in {
  perSystem = {
    computeFixture,
    pkgs,
    lib,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      game-server-cli = let
        game =
          lib.findFirst (pkg: lib.getName pkg == "game")
          (throw "game CLI is not installed on the compute host")
          computeFixture.host.config.environment.systemPackages;
      in
        pkgs.runCommand "game-cli-admission" {nativeBuildInputs = [game pkgs.gnugrep];} ''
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
          status=0
          game status 'unknown game' >output 2>&1 || status=$?
          test "$status" = 2
          grep -F 'Unknown game: unknown game' output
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
    layout = import ../../../lib/service-layout.nix {inherit lib;};
    specs = import ./_specs.nix computeIdentity.deploymentPrefix links;
    steamGames = removeAttrs specs ["minecraft"];
    steamOperations = lib.mapAttrs (_: layout.mkGameOperation) steamGames;
    gameRecord = name: spec: let
      operation = steamOperations.${name} or null;
    in {
      game_admitted =
        if builtins.hasAttr spec.containerName config.containers
        then "1"
        else "0";
      unit = spec.guestService;
      node = spec.containerName;
      update_unit =
        if operation == null
        then ""
        else "${spec.guestService}-update";
      backup_source =
        if operation == null
        then ""
        else operation.sourceDir;
      backup_directory =
        if operation == null
        then ""
        else operation.backupsDir;
      archive_user =
        if operation == null
        then ""
        else spec.user;
    };
    shellValue = value: let
      escaped = lib.escapeShellArg value;
    in
      if escaped == value
      then "'${value}'"
      else escaped;
    gameLoader = ''
      load_game() {
        case "$1" in
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: spec: ''
            ${lib.escapeShellArg name})
          ${lib.concatStringsSep "\n" (lib.mapAttrsToList (key: value: "      ${key}=${shellValue value}") (gameRecord name spec))}
              ;;
        '')
        specs)}
          *) return 1 ;;
        esac
      }
    '';
    minecraft = config.local.gameOperations.minecraft or null;
    minecraftOperator = pkgs.callPackage ./_commands/minecraft-backup {policy = minecraft;};
  in {
    config = lib.mkIf config.local.features.game-server-tools.enable {
      environment.shellAliases.g = "game";
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "game";
          runtimeInputs = with pkgs; [bash coreutils gnugrep gnutar gzip sudo systemd];
          text =
            ''
              game_names=(${lib.escapeShellArgs (lib.attrNames specs)})
              readonly minecraft_operator=${lib.escapeShellArg (
                if minecraft == null
                then ""
                else "${minecraftOperator}/bin/minecraft-operator"
              )}
              readonly operator_sudo=${lib.escapeShellArg "${config.security.wrapperDir}/sudo"}
            ''
            + gameLoader
            + builtins.readFile ./game.sh;
        })
      ];
    };
  };
}
