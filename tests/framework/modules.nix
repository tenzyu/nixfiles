{lib, ...}: let
  modulesLib = import ../../modules/_internal/configurations/lib/modules.nix {inherit lib;};
  evaluate = kind: name: value: let
    result = lib.evalModules {
      modules = [
        {options.message = lib.mkOption {type = lib.types.str;};}
        (modulesLib.tagModule kind name {message = value;})
      ];
    };
  in {
    inherit (result.config) message;
    files = result.options.message.files;
  };
in {
  testPublicModuleAttrsDropsPrivate = {
    expr = modulesLib.publicModuleAttrs {
      _private = {x = 1;};
      public = {y = 2;};
      _alsoPrivate = {z = 3;};
    };
    expected = {
      public = {y = 2;};
    };
  };

  testModuleContributionsRetainDiagnosticOrigins = {
    expr = {
      system = evaluate "nixos" "alpha" "bar";
      home = evaluate "homeManager" "beta" "baz";
    };
    expected = {
      system = {
        message = "bar";
        files = ["flake.modules.nixos.alpha"];
      };
      home = {
        message = "baz";
        files = ["flake.modules.homeManager.beta"];
      };
    };
  };
}
