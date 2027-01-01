# Use the caller's T3 package so its provider and wrapper options survive.
{t3code}:
t3code.override {
  t3code-unwrapped = t3code.unwrapped.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./composer.patch ./commands.patch];
    patchFlags = ["-p1" "--fuzz=0"];
    postPatch =
      (old.postPatch or "")
      + ''
        cp ${./harnessCommands.ts} apps/server/src/harnessCommands.ts
        cp ${./harnessMenu.ts} apps/web/src/components/chat/harnessMenu.ts
      '';
  });
}
