{jay, rom, agenttransfer, gates}: let
  identity = p: {
    drv = p.drvPath;
    path = p.outPath;
  };
  # Admission describes a public package family, not a particular revision.
  # The trusted main review owns source/patch/vendor changes; Nix owns identity.
  licenses = p: let
    declared = p.meta.license or [];
    entries =
      if builtins.isList declared
      then declared
      else [declared];
  in
    map (l:
      if builtins.isAttrs l
      then l.spdxId or null
      else null)
    entries;

  candidate = {root, members, gate, package, repository, allowedLicenses}: let
    src = package.src or {};
    rev = if builtins.isAttrs src then src.rev or null else null;
    urls = if builtins.isAttrs src then src.urls or [] else [];
    # fetchFromGitHub's public archive source, tied to the selected revision.
    # Do not admit an opaque local source or an arbitrary mirror.
    archive = "https://github.com/${repository}/archive/${rev}.tar.gz";
    license = licenses package;
    eligible =
      builtins.isAttrs src
      && builtins.isString (src.owner or null)
      && builtins.isString (src.repo or null)
      && src.owner + "/" + src.repo == repository
      && builtins.isString rev
      && rev != ""
      && urls == [archive]
      && (src.url or archive) == archive
      && builtins.elem license allowedLicenses
      && licenses root == license;
  in {
    inherit eligible;
    root = identity root;
    members = map identity members;
    gate = identity gate;
    # Evidence, not an additional lockfile or an authorization fingerprint.
    source =
      if eligible
      then {inherit repository rev license; url = archive;}
      else null;
  };
in {
  agenttransfer = candidate {
    root = agenttransfer;
    members = [agenttransfer];
    gate = gates.agenttransfer;
    package = agenttransfer;
    repository = "shehryarsaroya/agenttransfer";
    allowedLicenses = [["MIT"]];
  };
  jay = candidate {
    root = jay;
    members = [jay];
    gate = gates.jay;
    package = jay;
    repository = "mahkoh/jay";
    allowedLicenses = [["GPL-3.0"] ["GPL-3.0-only"]];
  };
  operator-rom = candidate {
    root = rom;
    members = [rom rom.monitor];
    gate = gates.operator-rom;
    package = rom.monitor;
    repository = "manic-systems/rom";
    allowedLicenses = [["EUPL-1.2"]];
  };
}
