{
  rom,
  runCommand,
}: let
  monitor = rom.overrideAttrs (old: {
    patches = (old.patches or []) ++ [../../patches/operator-rom/ssh-store-identity.patch ../../patches/operator-rom/host-telemetry.patch ../../patches/operator-rom/terminal-log-boundary.patch];
  });
in
  runCommand "nixfiles-rom-${rom.version}" {
    inherit (rom) version;
    passthru = {inherit monitor;};
    meta = monitor.meta // {mainProgram = "nixfiles-rom";};
  } ''
    mkdir -p "$out/bin"
    ln -s ${monitor}/bin/rom "$out/bin/nixfiles-rom"
  ''
