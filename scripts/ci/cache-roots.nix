{jay, rom}: let
  identity = p: {
    drv = p.drvPath;
    path = p.outPath;
  };
  source = p: {
    source = toString p.src;
    cargo = toString p.cargoDeps;
    license = p.meta.license.spdxId;
    patches = map (builtins.hashFile "sha256") p.patches;
  };
  # Review binds the source and modifications, not the computed binary path.
  # A changed upstream source, vendor archive, license or patch needs review.
  # Keep the reviewed fingerprints alongside their corresponding-source offer
  # in docs/cookbook/ci-validation.md.
  candidate = root: members: reviewed: {
    inherit reviewed;
    root = identity root;
    members = map identity members;
  };
in {
  jay = candidate jay [jay] (source jay == {
    source = "/nix/store/yin6i9g4rh2i0sd980qgq7hvbsiwdzds-source";
    cargo = "/nix/store/cvvn76bqkgrzfs02mrv2zlizfkd9qmd3-jay-1.15.1-vendor";
    license = "GPL-3.0";
    patches = ["a27b547c31788791df99a693d65e9a1116bd2f81601f61552028989fa4b93056"];
  });
  operator-rom = candidate rom [rom rom.monitor] (source rom.monitor == {
    source = "/nix/store/l4vskxp8p6lfks6h2vscl9477f1ig36v-source";
    cargo = "/nix/store/i3d93215mqg2gy3bxpd1i0yap0bxwasq-rom-0.6.2-vendor";
    license = "EUPL-1.2";
    patches = [
      "f83c092032d003b1a191a5edc6f431de4ca40a529dab4b8a06eb3003d64cc0e6"
      "971db45fbc7e7fbcdd4b3098daa4c3cdae17013d8108bcb6868790bf262b693a"
      "54bb675afd47f9b82168bbf90247e2e498eebf5d472e3e22c623cf2daa6c70e1"
    ];
  } && builtins.hashFile "sha256" ../../pkgs/operator-rom/package.nix == "1cbfc0c5f22cb98e6babe3284b4458115d6a7bfff91fe0ad313d29032cddf2ac");
}
