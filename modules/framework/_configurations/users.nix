{
  features,
  users,
  nixosModules,
  sharedModules,
}: configurationName: {
  config,
  lib,
  helpers,
  ...
}: let
  accounts = users.enabledUsers config.local.users;
  selected = lib.concatMap (user: features.enabledFeatureNames user.features) (lib.attrValues accounts);
  counterparts = lib.filter (name: builtins.hasAttr name nixosModules) (lib.unique selected);
  disabled = lib.filterAttrs (_: user: !user.enable) config.local.users;
in {
  local.features = lib.genAttrs counterparts (_: {enable = lib.mkDefault true;});
  assertions =
    map (name: {
      assertion = config.local.features.${name}.enable;
      message = ''
        A Home Manager user enabled feature '${name}', but its NixOS
        counterpart is disabled. Enable local.features.${name} on the host
        or disable the user feature; a partial projection is not supported.
      '';
    })
    counterparts
    ++ lib.mapAttrsToList (name: _: {
      assertion = !(builtins.hasAttr name config.users.users) && !(builtins.hasAttr name config.home-manager.users);
      message = "Disabled managed user '${name}' still has a native account or Home Manager configuration.";
    })
    disabled;

  users.groups = lib.mapAttrs (_: _: {}) accounts;
  users.users =
    lib.mapAttrs (name: user: {...}: {
      imports = [user.accountModule];
      isNormalUser = lib.mkDefault true;
      group = name;
    })
    accounts;

  home-manager = {
    inherit sharedModules;
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-backup";
    extraSpecialArgs = {inherit helpers configurationName;};
    users =
      lib.mapAttrs (_: user: {...}: {
        imports = [user.homeModule];
        local.context.flakePath = config.local.context.flakePath;
        local.features = features.compactFeatureSet user.features;
      })
      accounts;
  };
}
