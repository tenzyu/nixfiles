{...}: let
  # Separate Zero release from the Splitcast product input. Immutable source
  # pin until release CI provides a NAR hash for a separate flake lock entry.
  zero = builtins.fetchGit {
    url = "https://github.com/tenzyu/splitcast";
    ref = "refs/heads/release/splitcast-zero-v0.1.0";
    rev = "58e054deb1ff9b0d12b05e37737b8c3ac47d179a";
  };
in {
  flake.modules.homeManager.obs-studio = {
    config,
    lib,
    ...
  }: {
    imports = ["${zero}/splitcast-zero/nix/home-manager.nix"];
    config = lib.mkIf config.local.features.obs-studio.enable {
      programs.obs-studio.enable = true;
    };
  };
}
