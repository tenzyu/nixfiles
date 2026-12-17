let
  registry = import ./cache-roots.nix;
  package = owner: repo: rev: license: suffix: {
    drvPath = "/nix/store/${suffix}-${repo}.drv";
    outPath = "/nix/store/${suffix}-${repo}";
    meta.license.spdxId = license;
    src = rec {
      inherit owner repo rev;
      urls = ["https://github.com/${owner}/${repo}/archive/${rev}.tar.gz"];
      url = builtins.head urls;
    };
    cargoDeps = "/nix/store/${suffix}-vendor";
    patches = ["/nix/store/${suffix}-patch"];
  };
  agenttransfer = package "shehryarsaroya" "agenttransfer" "v1" "MIT" "old";
  jay = package "mahkoh" "jay" "v1" "GPL-3.0" "old";
  monitor = package "manic-systems" "rom" "v1" "EUPL-1.2" "old";
  wrapper = m: suffix: {
    drvPath = "/nix/store/${suffix}-wrapper.drv";
    outPath = "/nix/store/${suffix}-wrapper";
    inherit (m) meta;
    monitor = m;
  };
  gate = name: suffix: {
    drvPath = "/nix/store/${suffix}-gate-${name}.drv";
    outPath = "/nix/store/${suffix}-gate-${name}";
  };
  gates = suffix: {
    agenttransfer = gate "agenttransfer" suffix;
    jay = gate "jay" suffix;
    operator-rom = gate "rom" suffix;
  };
  roots = j: m: suffix: registry {
    inherit agenttransfer;
    jay = j;
    rom = wrapper m suffix;
    gates = gates suffix;
  };
  original = roots jay monitor "old";
  newJay = (package "mahkoh" "jay" "v2" "GPL-3.0-only" "new") // {
    patches = ["/nix/store/another-patch" "/nix/store/added-patch"];
  };
  newMonitor = package "manic-systems" "rom" "v2" "EUPL-1.2" "new";
  updated = roots newJay newMonitor "new";
  denyJay = j: !(roots j monitor "old").jay.eligible;
  denyRom = m: !(roots jay m "old").operator-rom.eligible;
in
  assert original.agenttransfer.eligible;
  assert original.agenttransfer.members == [original.agenttransfer.root];
  assert original.jay.eligible && original.operator-rom.eligible;
  # The only version-specific values are derived identities and evidence.
  assert updated.jay.eligible && updated.operator-rom.eligible;
  assert updated.jay.root.path != original.jay.root.path;
  assert updated.operator-rom.root.path != original.operator-rom.root.path;
  assert (builtins.elem {drv = newMonitor.drvPath; path = newMonitor.outPath;} updated.operator-rom.members);
  assert updated.jay.source.rev == "v2";
  assert updated.jay.gate.path == (gates "new").jay.outPath;
  assert updated.operator-rom.gate.drv == (gates "new").operator-rom.drvPath;
  assert (roots (jay // {patches = []; cargoDeps = "changed";}) monitor "old").jay.eligible;
  assert denyJay (package "other" "jay" "v2" "GPL-3.0" "new");
  assert denyJay (package "mahkoh" "jay" "v2" "unfree" "new");
  assert denyJay (jay // {src = "/private/source";});
  assert denyJay (jay // {src = {};});
  assert denyJay (jay // {src = jay.src // {urls = ["https://private.example/jay.tar.gz"];};});
  assert denyJay (jay // {src = jay.src // {url = "https://private.example/jay.tar.gz";};});
  assert denyJay (jay // {src = jay.src // {urls = jay.src.urls ++ ["https://private.example/jay.tar.gz"];};});
  assert denyJay (jay // {meta.license = [{spdxId = "GPL-3.0";} {spdxId = "unfree";}];});
  assert denyRom (package "manic-systems" "rom" "v2" "unfree" "new");
  assert !(registry {inherit jay agenttransfer; gates = gates "old"; rom = (wrapper monitor "old") // {meta.license.spdxId = "unfree";};}).operator-rom.eligible;
  true
