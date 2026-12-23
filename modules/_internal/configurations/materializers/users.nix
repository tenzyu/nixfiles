{
  lib,
  nixosModules,
  usersLib,
}: rec {
  userSeededNixosFeaturesModule = {
    config,
    lib,
    ...
  }: let
    users = usersLib.enabledUsers config.local.users;

    inherit (import ../../../../lib/features.nix {inherit lib;}) enabledFeatureNames;
    enabledUserFeatureNames = lib.unique (
      lib.concatMap (user: enabledFeatureNames user.features) (lib.attrValues users)
    );

    names = lib.filter (name: builtins.hasAttr name nixosModules) enabledUserFeatureNames;
  in {
    config = {
      local.features = lib.genAttrs names (_name: {
        enable = lib.mkDefault true;
      });
      assertions =
        map (name: {
          assertion = config.local.features.${name}.enable;
          message = ''
            A Home Manager user enabled feature '${name}', but its NixOS
            counterpart is disabled. Enable local.features.${name} on the host
            or disable the user feature; a partial projection is not supported.
          '';
        })
        names;
    };
  };

  nixosUserAccountsModule = {
    config,
    lib,
    ...
  }: let
    users = usersLib.enabledUsers config.local.users;
  in {
    config = {
      users.groups =
        lib.mapAttrs (_name: _user: {}) users;

      users.users =
        lib.mapAttrs (name: user: {...}: {
          imports = [
            user.accountModule
            {
              isNormalUser = lib.mkDefault true;
              group = name;
            }
          ];
        })
        users;

      assertions = lib.mapAttrsToList (name: _: {
        assertion = !(builtins.hasAttr name config.users.users) && !(builtins.hasAttr name config.home-manager.users);
        message = "Disabled managed user '${name}' still has a native account or Home Manager configuration.";
      }) (lib.filterAttrs (_: user: !user.enable) config.local.users);
    };
  };
}
