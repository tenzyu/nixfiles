{lib, ...}: {
  perSystem = {gamescopeFixture, ...}: {
    frameworkSuites.native-policy = {
      testGamescopeNativeRealtimePolicy = {
        expr = {
          nativeCapability = gamescopeFixture.security.wrappers.gamescope.capabilities;
          nativeRt = lib.elem "--rt" gamescopeFixture.programs.gamescope.args;
          duplicateRt = lib.elem "--rt" gamescopeFixture.programs.steam.gamescopeSession.args;
        };
        expected = {
          nativeCapability = "cap_sys_nice+pie";
          nativeRt = true;
          duplicateRt = false;
        };
      };
    };
  };
}
