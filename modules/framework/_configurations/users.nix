{
  features,
  users,
  nixosModules,
  profileModules,
}: configurationName: hostHomeModules: {
  config,
  lib,
  pkgs,
  helpers,
  ...
}: let
  inherit (lib) mkOption types;
  accounts = users.enabledUsers config.local.users;
  selected = lib.concatMap (user: features.enabledFeatureNames user.features) (lib.attrValues accounts);
  counterparts = lib.filter (name: builtins.hasAttr name nixosModules) (lib.unique selected);
  disabled = lib.filterAttrs (_: user: !user.enable) config.local.users;
in {
  imports = [./activate.nix];
  options.local = {
    profiles = mkOption {
      type = types.attrsOf (types.submoduleWith {
        class = "user";
        specialArgs = {
          inherit pkgs helpers configurationName;
          osConfig = config;
        };
        modules =
          profileModules
          ++ config.local.profileModules
          ++ [
            ({name, ...}: {
              home.username = lib.mkDefault config.users.users.${name}.name;
              home.homeDirectory = lib.mkDefault config.users.users.${name}.home;
            })
          ];
      });
      default = {};
      description = "Native profiles evaluated in their own user module class.";
    };
    profileModules = mkOption {
      type = types.listOf types.deferredModule;
      default = [];
      internal = true;
      description = "Additional modules imported by every native user profile on the host.";
    };
  };

  config = {
    local.features = lib.genAttrs counterparts (_: {enable = lib.mkDefault true;});
    assertions =
      map (name: {
        assertion = config.local.features.${name}.enable;
        message = "A user profile enabled feature '${name}', but its NixOS counterpart is disabled.";
      })
      counterparts
      ++ lib.mapAttrsToList (name: _: {
        assertion = !(builtins.hasAttr name config.users.users) && !(builtins.hasAttr name config.local.profiles);
        message = "Disabled managed user '${name}' still has a native account or user profile.";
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
    local.profiles =
      lib.mapAttrs (_: user: {...}: {
        imports = [user.homeModule] ++ hostHomeModules;
        local.context.flakePath = config.local.context.flakePath;
        local.features = lib.mapAttrs (name: selection: {
          # Keep the account declaration's source when projecting into the profile.
          enable = lib.mkMerge (map (file:
              lib.mkDefinition {
                inherit file;
                value = selection.enable;
              })
            user.featureSelectionLocations.${name});
        }) (features.compactFeatureSet user.features);
      })
      accounts;
  };
}
