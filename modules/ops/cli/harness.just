set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list harness

# Bootstrap or repair the manager from a trusted committed checkout before activation.
init checkout:
    @[[ -d $1 && $1 != -* ]]
    @launcher=$(just realise nixosConfigurations.neko7.config.local.profiles.tenzyu.local.agentHarness.package); "$launcher/bin/harness" release init "$1"

# Build and test a pending revision without selecting it.
update checkout:
    @[[ -d $1 && $1 != -* ]]
    @harness release update "$1"

# Inspect selected and pending revisions.
status:
    @manager="$HOME/.local/state/agent-harness/manager/bin/harness"; \
    if [[ -x $manager ]]; then "$manager" release status; else harness release status; fi

# Promote the reviewed pending revision.
switch:
    @harness release switch

# Recover the previous selection.
rollback:
    @harness release rollback

# Test the committed manager and both adapters in isolated check homes.
check checkout:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ -d $1 && $1 != -* ]]
    repo=$(realpath -- "$1")
    changes=$(git -C "$repo" status --porcelain)
    local_changes=$(git status --porcelain)
    [[ -z $changes && -z $local_changes ]]
    nix build --no-link --no-update-lock-file --no-write-lock-file --expr '
      {tree, ref}: let
        checks = (builtins.getFlake tree).checks.x86_64-linux;
        release = builtins.getFlake ref;
        test = drv: drv.overrideAttrs {
          harnessRelease = release.packages.x86_64-linux.default;
          realHarness = "1";
        };
      in [release.checks.x86_64-linux.unit-tests (test checks.t3-antigravity) (test checks.codex-rtk-artifacts)]
    ' --argstr tree "git+file://$PWD?rev=$(git rev-parse HEAD)" \
      --argstr ref "git+file://$repo?rev=$(git -C "$repo" rev-parse HEAD)"
