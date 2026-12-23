# Tiny real Nix DAGs; no production package build or publication credential.
{pkgs}: let
  identity = p: {
    drv = p.drvPath;
    path = p.outPath;
  };
  package = name:
    pkgs.runCommand "cache-gate-fixture-${name}" {} ''
      printf '%s\n' "${name}" > "$out"
    '';
  a = package "a";
  b = package "b";
  gate = name: p: pass:
    pkgs.runCommand "cache-gate-fixture-${name}-${
      if pass
      then "pass"
      else "fail"
    }" {} ''
      test -s ${p}
      ${
        if pass
        then "touch $out"
        else "echo 'intentional verification failure' >&2; exit 1"
      }
    '';
  aGate = gate "a" a true;
  bGate = gate "b" b true;
  badBGate = gate "b" b false;
  unrelated = pkgs.runCommand "cache-gate-fixture-unrelated-failure" {} "exit 1";
  policy = pkgs.runCommand "cache-gate-fixture-policy" {} "touch $out";
  candidate = p: check: {
    eligible = true;
    root = identity p;
    members = [(identity p)];
    gate = identity check;
    source = {
      repository = "fixture";
      rev = "test";
      license = ["fixture"];
    };
  };
  scenario = name: bCheck: policyCheck: extra: expected: let
    aggregate = pkgs.linkFarm "cache-gate-fixture-${name}" (pkgs.lib.mapAttrsToList (name: path: {
        inherit name path;
      }) ({
          a = aGate;
          b = bCheck;
          policy = policyCheck;
        }
        // extra));
  in {
    inherit expected;
    validation = identity aggregate;
    registry = {
      validationDrv = aggregate.drvPath;
      policyGate = identity policyCheck;
      roots = {
        a = candidate a aGate;
        b = candidate b bCheck;
      };
    };
  };
in {
  unrelated = scenario "unrelated" bGate policy {inherit unrelated;} ["a" "b"];
  failedPackage = scenario "failed-package" badBGate policy {} ["a"];
  failedPolicy = scenario "failed-policy" bGate unrelated {} null;
}
