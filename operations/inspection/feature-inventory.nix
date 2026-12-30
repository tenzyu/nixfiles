# Supporting subdomain: read-only projection of the real configuration/module
# definitions. No stored registry, feature evaluator or precedence simulation.
{lib}: {
  flake,
  hostDefinitions,
  checkDefinitions,
  homeDefinitions,
  moduleDefinitions,
}: let
  root = toString flake.outPath + "/";
  localFile = file: let
    clean = builtins.head (lib.splitString ", via option " (builtins.head (lib.splitString "#" (toString file))));
    relative = lib.removePrefix root clean;
  in
    if lib.hasPrefix root clean && (lib.hasPrefix "modules/" relative || lib.hasPrefix "operations/" relative)
    then relative
    else null;
  localFiles = locations: lib.unique (builtins.filter (p: p != null) (map localFile locations));
  # Invert source definitions once per scope instead of scanning every
  # definition again for every feature row. Values remain lazy: selection
  # only checks the existence of enable, registration only its key.
  sourceIndex = definitions: path: include:
    lib.zipAttrsWith (_: lib.unique) (lib.concatMap (
        d: let
          file = localFile d.file;
          entries =
            if builtins.isAttrs d.value
            then lib.attrByPath path {} d.value
            else {};
        in
          lib.optional (file != null && builtins.isAttrs entries)
          (lib.mapAttrs (_: _: file) (lib.filterAttrs (_: include) entries))
      )
      definitions);
  registrationSources =
    lib.genAttrs ["nixos" "homeManager"]
    (class: sourceIndex moduleDefinitions ["modules" class] (_: true));
  nativeOrigins = opts:
    lib.mapAttrs (_: option: let
      locations = lib.unique (map (d: toString d.file) option.enable.definitionsWithLocations);
    in {
      inherit locations;
      files = localFiles locations;
    })
    opts;

  # Embedded HM submodule options are not exposed as an evaluated options tree
  # by the outer NixOS config. Extend only the inspection evaluation, never
  # the deployed host, to read the real HM option definitions.
  homeProbe = {
    lib,
    options,
    ...
  }: {
    options.local.operatorFeatureOrigins = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.raw;
      internal = true;
      readOnly = true;
    };
    config.local.operatorFeatureOrigins = nativeOrigins options.local.features;
  };

  hosts =
    lib.mapAttrs (_: host:
      host.extendModules {modules = [{home-manager.sharedModules = [homeProbe];}];})
    flake.nixosConfigurations;

  rowsFor = {
    configuration,
    user,
    scope,
    features,
    selections,
    moduleClass,
    originPrefix,
  }: let
    selectionSources =
      map (s:
        sourceIndex s.definitions s.path
        (value: builtins.isAttrs value && value ? enable))
      selections;
  in
    lib.mapAttrsToList (feature: value: {
      inherit configuration user scope feature moduleClass;
      enabled = value.enable;
      originPath = originPrefix ++ [feature];
      sources = {
        selection = lib.unique (lib.concatMap (index: index.${feature} or []) selectionSources);
        registration = registrationSources.${moduleClass}.${feature} or [];
      };
    })
    features;

  hostRows =
    lib.mapAttrsToList (configuration: host: let
      inherit (host) config;
      seed = path: {
        definitions = hostDefinitions;
        path = [configuration "module"] ++ path;
      };
    in
      rowsFor {
        inherit configuration;
        user = null;
        scope = "system";
        features = config.local.features;
        selections = [(seed ["local" "features"])];
        moduleClass = "nixos";
        originPrefix = ["nixos" configuration "system"];
      }
      ++ lib.concatLists (lib.mapAttrsToList (user: home:
          rowsFor {
            inherit configuration user;
            scope = "home";
            features = home.local.features;
            selections = [
              (seed ["local" "users" user "features"])
              (seed ["local" "users" user "homeModule" "local" "features"])
              (seed ["home-manager" "users" user "local" "features"])
            ];
            moduleClass = "homeManager";
            originPrefix = ["nixos" configuration "home" user];
          })
        config.home-manager.users))
    hosts;

  standaloneRows =
    lib.mapAttrsToList (configuration: home:
      rowsFor {
        inherit configuration;
        user = home.config.home.username;
        scope = "standalone";
        features = home.config.local.features;
        selections = [
          {
            definitions = homeDefinitions;
            path = [configuration "module" "local" "features"];
          }
        ];
        moduleClass = "homeManager";
        originPrefix = ["standalone" configuration];
      })
    flake.homeConfigurations;
in {
  checkSources = sourceIndex checkDefinitions [] (_: true);
  claims = lib.mapAttrs (_: host: host.claims) (import ./inspect-hosts.nix hosts);
  features = lib.concatLists (hostRows ++ standaloneRows);
  # Lazy per-scope lookup; the browser requests origins only for a selected row.
  origins = {
    nixos =
      lib.mapAttrs (_: host: {
        system = nativeOrigins host.options.local.features;
        home = lib.mapAttrs (_: home: home.local.operatorFeatureOrigins) host.config.home-manager.users;
      })
      hosts;
    standalone = lib.mapAttrs (_: home: nativeOrigins home.options.local.features) flake.homeConfigurations;
  };
}
