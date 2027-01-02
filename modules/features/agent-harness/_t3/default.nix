# Use the caller's T3 package so its provider and wrapper options survive.
{t3code}:
t3code.override ({callPackage, ...}: let
  gitMinimal = callPackage ({gitMinimal}: gitMinimal) {};
in {
  t3code-unwrapped = t3code.unwrapped.overrideAttrs (old: {
    patches =
      (old.patches or [])
      ++ [
        ./composer.patch
        ./commands.patch
        ./restart-selection-test.patch
        ./restart-selection.patch
      ];
    patchFlags = ["-p1" "--fuzz=0"];
    nativeBuildInputs = old.nativeBuildInputs ++ [gitMinimal];
    preBuild =
      (old.preBuild or "")
      + ''
        pnpm --dir apps/server test src/orchestration-v2/ProjectionRecovery.test.ts \
          -t 'a parent resumes its cut turn'
      '';
    postPatch =
      (old.postPatch or "")
      + ''
        cp ${./harnessCommands.ts} apps/server/src/harnessCommands.ts
        cp ${./harnessMenu.ts} apps/web/src/components/chat/harnessMenu.ts
      '';
  });
})
