{
  lib,
  rom,
  runCommand,
}: let
  monitor = rom.overrideAttrs (old: {
    patches = (old.patches or []) ++ lib.optional (rom.version == "0.6.2") ./compact-store-view.patch;
  });
in
  runCommand "nixfiles-rom-${rom.version}" {
    inherit (rom) version;
    meta = monitor.meta // {mainProgram = "nixfiles-rom";};
  } ''
    mkdir -p "$out/bin"
    ln -s ${monitor}/bin/rom "$out/bin/nixfiles-rom"
  ''
