{
  withPackageTest,
  rom,
  runCommand,
}: let
  monitor = rom.overrideAttrs (old: {
    # Remove when ROM exposes phase events and stable live output. Verify operator-interface and package-operator-rom without this patch.
    # Remove when ROM preserves SSH store identity across transfers. Verify operator-interface and package-operator-rom without this patch.
    patches = (old.patches or []) ++ [./ssh-store-identity.patch ./operator.patch];
    patchFlags = (old.patchFlags or ["-p1"]) ++ ["--fuzz=0"];
    postPatch =
      (old.postPatch or "")
      + ''
        install -Dm644 ${./operator.rs} rom/src/types/operator.rs
      '';
  });
in
  withPackageTest "operator-rom" ./test.nix (runCommand "nixfiles-rom-${rom.version}" {
      inherit (rom) version;
      passthru = {inherit monitor;};
      meta = monitor.meta // {mainProgram = "nixfiles-rom";};
    } ''
      mkdir -p "$out/bin"
      ln -s ${monitor}/bin/rom "$out/bin/nixfiles-rom"
    '')
