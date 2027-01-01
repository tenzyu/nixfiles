#!/usr/bin/env bash
set -euo pipefail
chmod u+w modules/ops/cli
sed -i "s|nix run .#inspect-config --|$INSPECT_CONFIG|g" modules/ops/cli/{feature,config}.just
git init -q
git config user.name fixture
git config user.email fixture@example.invalid
cat > flake.nix <<'NIX'
{
  outputs = {self}: {
    debug.flake = self.outputs;
    checks.x86_64-linux = {
      radio-preservation = {};
      connectivity = {};
      validation.plan.focused = [];
    };
    nixosConfigurations.fixture.options.services.test.enable.definitionsWithLocations = [{file = "fixture.nix";}];
    nixosConfigurations.fixture.config = {
      services.test.enable = true;
      system.build.toplevel.drvPath = "before.drv";
      local.profiles.dev = {};
      systemd.units."nixfiles-profile-dev.service".unit.drvPath = "home.drv";
      environment.etc."preservation.json".text = builtins.toJSON [
        {owner = "radio"; path = "/var/lib/radio";}
      ];
    };
    featureInventory = {
      checkSources.connectivity = ["aggregate.nix"];
      checkOwners.connectivity = ["radio.nix"];
      claims.fixture = builtins.fromJSON self.nixosConfigurations.fixture.config.environment.etc."preservation.json".text;
      origins.fixture.radio.files = ["effective.nix"];
      features = [
        {
          configuration = "fixture";
          scope = "system";
          user = null;
          feature = "radio";
          enabled = true;
          originPath = ["fixture" "radio"];
          sources = {
            selection = ["host.nix"];
            registration = ["radio.nix"];
          };
        }
      ];
    };
  };
}
NIX
echo '{ local.features.receiver.enable = true; source = ./assets; theme = "${./assets}/theme.toml"; tests = "${./assets}/test-*.sh"; }' > radio.nix
echo 'local.features.radio.enable' > host.nix
echo 'local.features.radio-tools.enable' > unrelated.nix
mkdir -p tests assets
touch effective.nix aggregate.nix
echo radio > tests/receiver.ts
echo radio > assets/theme.toml
echo true > assets/test-radio.sh
echo 'unreferenced' > assets/LICENSE
git add .
git commit -qm baseline
touch untracked.nix
if report=$(just checks plan 2>&1); then exit 1; fi
grep -Fx untracked.nix <<< "$report"
rm untracked.nix
just checks plan | jq -e '.focused == []'
test "$(just config hosts)" = fixture
test "$(just config value fixture services.test.enable)" = true
test "$(just config origins fixture services.test.enable)" = fixture.nix
test "$(just feature data | jq -r '.[].feature')" = radio
graph=$("$INSPECT_CONFIG" graph)
jq -e 'any(.links[]; .source == "file:aggregate.nix" and .relation == "declares" and .target == "check:connectivity" and .confidence == "EXTRACTED") and
       any(.links[]; .source == "file:radio.nix" and .relation == "owns" and .target == "check:connectivity") and
       any(.links[]; .source == "file:effective.nix" and .relation == "defines")' "$graph"
git ls-files | sort > expected
jq -r '.nodes[] | select(.community_name == "file") | .source_file' "$graph" | sort > actual
diff -u expected actual
graph=$("$INSPECT_CONFIG" graph radio)
jq -e 'any(.links[]; .relation == "preserves" and .target == "claim:fixture:/persist/var/lib/radio")' "$graph"
jq -e 'any(.links[]; .source == "file:radio.nix" and .target == "directory:assets") and
       any(.links[]; .source == "file:radio.nix" and .target == "file:assets/theme.toml") and
       any(.links[]; .source == "file:radio.nix" and .relation == "matches" and .target == "file:assets/test-radio.sh") and
       all(.links[]; .source != "file:radio.nix" or .target != "file:assets/LICENSE")' "$graph"
just feature impact radio > report
grep -F 'fixture/system  on' report
grep -F 'effective  effective.nix' report
grep -F 'radio-preservation' report
grep -F 'connectivity  radio.nix' report
grep -F 'receiver' report
grep -F 'host.nix:1' report
grep -F 'tests/receiver.ts:1' report
grep -F 'assets/theme.toml:1' report
if grep -F 'unrelated.nix' report; then exit 1; fi
if just feature impact unknown; then exit 1; fi
sed -i 's/before.drv/after.drv/;s/home.drv/profile.drv/;s/enabled = true/enabled = false/;s/owner = "radio"/owner = "receiver"/' flake.nix
graph=$("$INSPECT_CONFIG" graph radio)
jq -e 'any(.links[]; .relation == "disables") and all(.links[]; .relation != "preserves")' "$graph"
just config diff > changes
grep -F 'system/fixture  before.drv -> after.drv' changes
grep -F 'home/fixture/dev  home.drv -> profile.drv' changes
grep -F 'feature/fixture/system/radio  on -> off' changes
grep -F 'persist/fixture/var/lib/radio  radio -> receiver' changes
just feature retire radio HEAD > report
grep -F 'fixture /persist/var/lib/radio  current or overlapping: receiver' report
grep -F 'Enabled in: none' report
just config diff HEAD "$(git rev-parse HEAD)" | grep -F 'No changes'
sed -i 's/checks.x86_64-linux = {/checks = throw "checks forced"; unused = {/;s/"after.drv"/throw "build forced"/' flake.nix
"$INSPECT_CONFIG" graph radio > /dev/null
if just config diff WORKTREE WORKTREE; then exit 1; fi
