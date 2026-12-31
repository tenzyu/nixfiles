{lib}: {
  flake,
  checks,
  hostDefinitions,
  options,
  moduleDefinitions,
}: let
  root = toString flake.outPath + "/";
  localFile = file: let
    clean = builtins.head (lib.splitString ", via option " (builtins.head (lib.splitString "#" (toString file))));
    relative = lib.removePrefix root clean;
  in
    if lib.hasPrefix root clean && (lib.hasPrefix "modules/" relative || lib.hasPrefix "operations/" relative)
    then
      if !(lib.hasSuffix ".nix" relative) && builtins.pathExists (clean + "/default.nix")
      then relative + "/default.nix"
      else relative
    else null;
  localFiles = locations: lib.unique (builtins.filter (p: p != null) (map localFile locations));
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
    lib.genAttrs ["nixos" "user"]
    (class: sourceIndex moduleDefinitions ["modules" class] (_: true));
  nativeOrigins = opts:
    lib.mapAttrs (_: option: let
      locations = lib.unique (map (d: toString d.file) option.enable.definitionsWithLocations);
    in {
      inherit locations;
      files = localFiles locations;
    })
    opts;

  # Read evaluated user module definitions inside the profile fixpoint.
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
      host.extendModules {modules = [{local.profileModules = [homeProbe];}];})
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
              (seed ["local" "profiles" user "local" "features"])
            ];
            moduleClass = "user";
            originPrefix = ["nixos" configuration "home" user];
          })
        config.local.profiles))
    hosts;

  checkSources = sourceIndex options.checks.definitionsWithLocations [] (_: true);
in {
  inherit checkSources;
  checkOwners = let
    forwarded = sourceIndex (options.patchedChecks.definitionsWithLocations ++ options.deferredChecks.definitionsWithLocations) [] (_: true);
    packageChecks = lib.filter (lib.hasPrefix "package-") (lib.attrNames checkSources);
  in
    forwarded
    // lib.genAttrs packageChecks (name: [(lib.removePrefix root (toString checks.${name}.passthru.testSource))]);
  claims = lib.mapAttrs (_: host: host.claims) (import ./inspect-hosts.nix hosts);
  features = lib.concatLists hostRows;
  origins = {
    nixos =
      lib.mapAttrs (_: host: {
        system = nativeOrigins host.options.local.features;
        home = lib.mapAttrs (_: home: home.local.operatorFeatureOrigins) host.config.local.profiles;
      })
      hosts;
  };
}
