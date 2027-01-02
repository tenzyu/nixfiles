{
  config,
  lib,
  pkgs,
  ...
}: let
  profiles = config.local.profiles;
  session = import ./session.nix {inherit lib;};
  systemctl = "${config.systemd.package}/bin/systemctl";
  unitName = name: "nixfiles-profile-${name}";
  forUser = accounts: render:
    lib.concatStringsSep "\n" (lib.mapAttrsToList (name: profile: ''
        ${lib.escapeShellArg profile.home.username})
          ${render name profile}
          ;;
      '')
      accounts);
  userManagerStart = pkgs.writeShellScript "start-nixfiles-profile" ''
    user=$(${pkgs.coreutils}/bin/id -nu -- "$1") || exit 1
    case "$user" in
      ${forUser profiles (name: _: "exec ${systemctl} start ${lib.escapeShellArg (unitName name + ".service")}")}
    esac
  '';
  environment = profile: let
    inherit (profile) home;
    expand = value: lib.replaceStrings ["$HOME"] [home.homeDirectory] (session.string value);
    vars =
      (lib.getAttrs ["XDG_CONFIG_HOME" "XDG_DATA_HOME" "XDG_CACHE_HOME" "XDG_STATE_HOME" "XDG_BIN_HOME"] home.sessionVariables)
      // profile.systemd.user.sessionVariables
      // {
        PATH = lib.concatStringsSep ":" (home.sessionPath
          ++ [
            "/run/wrappers/bin"
            "${home.homeDirectory}/.nix-profile/bin"
            "${profile.xdg.stateHome}/nix/profile/bin"
            "${home.profileDirectory}/bin"
            "/nix/var/nix/profiles/default/bin"
            "/run/current-system/sw/bin"
          ]);
      };
  in
    lib.mapAttrs (name: value: let
      expanded = expand value;
    in
      assert lib.assertMsg (builtins.match "[A-Za-z_][A-Za-z0-9_]*" name != null && !(lib.hasInfix "\n" expanded))
      "Invalid user manager environment variable '${name}'"; expanded)
    (lib.filterAttrs (_: value: value != null) vars);
  renderEnvironment = profile:
    lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "printf '%s\\n' ${lib.escapeShellArg "${name}=${value}"}")
      (environment profile));
  userEnvironment = pkgs.writeShellScript "nixfiles-profile-environment" ''
    case "$(${pkgs.coreutils}/bin/id -un)" in
      ${forUser profiles (_: renderEnvironment)}
    esac
  '';
  scriptSource = lib.fileset.toSource {
    root = ./.;
    fileset = ./apply-files.py;
  };
  renderFiles = root: files:
    lib.mapAttrsToList (_: file: {
      path =
        if lib.hasPrefix "/" file.target
        then file.target
        else root + "/" + file.target;
      source =
        if file.content ? source
        then "${file.content.source.path}"
        else "${file.source}";
      recursive =
        if file.content ? source
        then file.content.source.recursive
        else false;
    }) (lib.filterAttrs (_: file: file.enable) files);
  renderUnits = suffix: units:
    lib.mapAttrs' (
      name: unit: let
        filename = "${name}.${suffix}";
        text = lib.generators.toINI {
          listsAsDuplicateKeys = true;
          mkKeyValue = key: value: "${key}=${session.string value}";
        } (lib.filterAttrs (_: section: lib.any (value: value != []) (lib.attrValues section)) unit);
      in
        assert lib.assertMsg (builtins.match "[A-Za-z0-9_:@.-]+" name != null) "Invalid user unit name '${name}'";
          lib.nameValuePair filename {
            source = toString (pkgs.writeText filename text);
            targets = unit.Install.WantedBy;
          }
    )
    units;
  unitsFor = profile:
    renderUnits "service" profile.systemd.user.services // renderUnits "timer" profile.systemd.user.timers;
  unitFiles = units:
    lib.concatLists (lib.mapAttrsToList (
        unit: value:
          [
            {
              target = unit;
              inherit (value) source;
            }
          ]
          ++ map (target:
            assert lib.assertMsg (builtins.match "[A-Za-z0-9_:@.-]+[.]target" target != null) "Invalid user unit target '${target}'"; {
              target = "${target}.wants/${unit}";
              inherit (value) source;
            })
          value.targets
      )
      units);
  customConfig = lib.filterAttrs (_: profile: profile.xdg.configHome != "${profile.home.homeDirectory}/.config") profiles;
  # The user manager resolves its search paths independently of the
  # environment it passes to units. Expose custom XDG unit paths there.
  customUnits = pkgs.writeShellScript "nixfiles-custom-profile-units" ''
    case "$(${pkgs.coreutils}/bin/id -un)" in
      ${forUser customConfig (_: profile:
      lib.concatMapStringsSep "\n" (file: let
        target = lib.escapeShellArg file.target;
        path = lib.escapeShellArg "${profile.xdg.configHome}/systemd/user/${file.target}";
      in ''
        if [ "$( ${pkgs.coreutils}/bin/readlink -- ${path} )" = ${lib.escapeShellArg file.source} ]; then
          ${pkgs.coreutils}/bin/mkdir -p -- "$1"/${lib.escapeShellArg (dirOf file.target)}
          ${pkgs.coreutils}/bin/ln -s -- ${path} "$1"/${target}
        fi
      '') (unitFiles (unitsFor profile)))}
    esac
  '';
  deploy = name: profile: let
    inherit (profile) home xdg;
    units = unitsFor profile;
    unitLinks = map (file: {
      path = "${xdg.configHome}/systemd/user/${file.target}";
      inherit (file) source;
      recursive = false;
    }) (unitFiles units);
    dirs = xdg.userDirs;
    userDirs = builtins.attrValues (removeAttrs dirs ["enable" "createDirectories"]);
    wantedDirectories = lib.optionals (dirs.enable && dirs.createDirectories) (lib.filter (path: path != null) userDirs);
    files =
      renderFiles home.homeDirectory home.file
      ++ renderFiles xdg.configHome xdg.configFile
      ++ renderFiles xdg.dataHome xdg.dataFile
      ++ unitLinks;
    roots = [home.homeDirectory home.profileStateDirectory xdg.configHome xdg.dataHome xdg.cacheHome xdg.stateHome];
    manifest = pkgs.writeText "nixfiles-profile-${name}.json" (builtins.toJSON {
      home = home.homeDirectory;
      stateDirectory = home.profileStateDirectory;
      directories = [xdg.configHome xdg.dataHome xdg.cacheHome xdg.stateHome] ++ wantedDirectories;
      inherit files units;
      managerEnvironment = environment profile;
    });
  in {
    service = {
      description = "Apply the native profile for ${name}";
      wantedBy = ["multi-user.target"];
      unitConfig.RequiresMountsFor =
        map (path: builtins.toJSON (lib.replaceStrings ["%"] ["%%"] path))
        (lib.unique (roots ++ wantedDirectories ++ map (file: dirOf file.path) files));
      restartTriggers = [home.profilePackage (pkgs.writeText "profile-session" home.sessionScript)];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = home.username;
        UMask = "0077";
        ExecStart = "${pkgs.python3}/bin/python3 ${scriptSource}/apply-files.py ${manifest} ${systemctl}";
      };
    };
    reconcile = {
      description = "Reconcile the native profile user manager for ${name}";
      wantedBy = ["default.target"];
      after = ["default.target"];
      unitConfig = {
        # The target would otherwise order itself after its wanted services.
        DefaultDependencies = false;
        ConditionUser = home.username;
        Conflicts = "shutdown.target";
        Before = "shutdown.target";
      };
      serviceConfig = {
        Type = "oneshot";
        UMask = "0077";
        ExecStart = "${pkgs.python3}/bin/python3 ${scriptSource}/apply-files.py --reconcile-only ${manifest} ${systemctl}";
      };
    };
  };
  deployments = lib.mapAttrs deploy profiles;
in {
  config = lib.mkIf (profiles != {}) {
    assertions = lib.concatLists (lib.mapAttrsToList (name: profile:
        [
          {
            assertion = config.users.users ? ${name};
            message = "Native profile '${name}' requires a NixOS account.";
          }
          {
            assertion = profile.home.username == config.users.users.${name}.name && profile.home.homeDirectory == config.users.users.${name}.home;
            message = "Native profile '${name}' must use its NixOS account name and home.";
          }
        ]
        ++ profile.assertions)
      profiles);
    users.users = lib.mapAttrs (_: profile: {packages = [profile.home.profilePackage];}) profiles;
    environment.extraInit = ''
      case "$(${pkgs.coreutils}/bin/id -un)" in
        ${forUser profiles (_: profile: profile.home.sessionScript)}
      esac
    '';
    environment.etc."systemd/user-environment-generators/60-nixfiles-profile".source = userEnvironment;
    environment.etc."systemd/user-generators/nixfiles-profile" = lib.mkIf (customConfig != {}) {
      source = customUnits;
    };
    systemd.services =
      lib.mapAttrs' (name: deployment: lib.nameValuePair (unitName name) deployment.service) deployments
      // {
        # Logind can start a lingering manager before multi-user.target.
        # Apply that account's profile and wait for its mounts before launch.
        "user@" = {
          overrideStrategy = "asDropin";
          serviceConfig.ExecStartPre = ["+${userManagerStart} %i"];
        };
      };
    systemd.user.services =
      lib.mapAttrs' (name: deployment: lib.nameValuePair "${unitName name}-reconcile" deployment.reconcile) deployments;
  };
}
