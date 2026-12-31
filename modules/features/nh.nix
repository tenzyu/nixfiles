{self, ...}: {
  flake.wrappers.nh = {
    lib,
    wlib,
    ...
  }: {
    imports = [wlib.wrapperModules.nh];
    # Use nh's native defaults and keep its session variables under caller control.
    env = lib.mkForce {};
  };

  flake.modules.user.nh = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.nh.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.nh pkgs.just pkgs.operator-rom];
      home.sessionVariables = lib.mkIf (config.local.context.flakePath != null) {
        NH_OS_FLAKE = config.local.context.flakePath;
      };
    };
  };

  perSystem = {
    config,
    pkgs,
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
    inherit (adapterFixture) active embedded profileWith;
    standalone = profileWith {local.features.nh.enable = true;};
  in {
    checks.nh =
      pkgs.runCommand "nh-flake-precedence" {
        nativeBuildInputs = [config.packages.nh pkgs.nix];
        NIX_CONFIG = "experimental-features = nix-command flakes";
      } ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
        export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
        export NH_OS_FLAKE="$TMPDIR/session-flake" NH_FLAKE="$TMPDIR/generic-flake"
        if nh os build --dry --no-rom > session 2>&1; then exit 1; fi
        grep -F "Flake reference \`$NH_OS_FLAKE\`" session || { cat session >&2; exit 1; }
        cli_flake="$TMPDIR/cli-flake"
        if nh os build --dry --no-rom "$cli_flake" > cli 2>&1; then exit 1; fi
        grep -F "Flake reference \`$cli_flake\`" cli || { cat cli >&2; exit 1; }
        touch "$out"
      '';
    frameworkSuites.configurations.testNhFlakePathFollowsUserFeature = {
      expr = let
        withNh =
          (active.extendModules {
            modules = [{local.users.alice.features.nh.enable = true;}];
          }).config.local.profiles.alice;
      in {
        nixToolsEnabled = withNh.local.features.nix-tools.enable;
        withNh = withNh.home.sessionVariables.NH_OS_FLAKE;
        withoutNh = embedded.home.sessionVariables ? NH_OS_FLAKE;
        withoutPath = standalone.home.sessionVariables ? NH_OS_FLAKE;
      };
      expected = {
        nixToolsEnabled = false;
        withNh = "/fixture";
        withoutNh = false;
        withoutPath = false;
      };
    };
  };
}
