{
  inputs,
  self,
  ...
}: {
  perSystem = {system, ...}: let
    inherit (inputs.nixpkgs) lib;
    frameworkBase = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
      imports = [
        ./flake-parts.nix
        ./configurations.nix
      ];
      systems = [system];
      flake.lib.nixfilesOverlays = self.lib.nixfilesOverlays;
    };
    homeWith = host: user: settings: let
      users = host.options.local.profiles;
      extra = {
        file = "homeWith";
        value.${user} = settings;
      };
      merged = users.type.merge users.loc (users.definitionsWithLocations ++ [extra]);
    in
      assert users.highestPrio == lib.modules.defaultOverridePriority;
        merged.${user};
    adapterFixture = import ./_testing/adapter.nix {
      base = self.debug;
      inherit lib homeWith;
    };
    fixture = type: value:
      lib.mkOption {
        inherit type;
        default = value;
        readOnly = true;
        internal = true;
      };
  in {
    options.frameworkSuites = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf (lib.types.uniq lib.types.raw));
      default = {};
      description = "Behavioral cases grouped by the existing framework suite name.";
    };
    options.frameworkTesting = {
      frameworkBase = fixture lib.types.raw frameworkBase;
      homeWith = fixture (lib.types.functionTo (lib.types.functionTo (lib.types.functionTo lib.types.raw))) homeWith;
      adapterFixture = fixture lib.types.raw adapterFixture;
    };
  };
}
