{lib, ...}: let
  featuresLib = import ../../../public/lib/features.nix {inherit lib;};
  usersLib = import ../../../public/lib/users.nix {
    inherit lib;
    features = featuresLib;
  };
in {
  testEnabledUsersExcludesExplicitFalse = {
    expr = usersLib.enabledUsers {
      alice = {enable = false;};
      bob = {enable = true;};
    };
    expected = {
      bob = {enable = true;};
    };
  };

  testEnabledUsersIncludesImplicitEnabled = {
    expr = usersLib.enabledUsers {
      alice = {};
      carol = {enable = true;};
    };
    expected = {
      alice = {};
      carol = {enable = true;};
    };
  };
}
