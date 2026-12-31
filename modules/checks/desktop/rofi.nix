{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    rofi = config.packages.rofi;
    light = self.wrappers.rofi.wrap {
      inherit pkgs;
      flavor = "latte";
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      rofi-config = assert (desktopFixture.package "rofi").outPath == rofi.outPath;
        pkgs.runCommand "rofi-config" {
          nativeBuildInputs = [pkgs.xvfb-run pkgs.python3];
        } ''
          export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
          mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR"
          xvfb-run -a python3 - <<'PY'
          import json
          from pathlib import Path
          import re
          import subprocess

          def dump(exe, *args):
              return subprocess.check_output([exe, *args], text=True)

          def property_value(text, key):
              match = re.search(r"(?m)^\s*" + key + r"\s*:\s*([^;]+);", text)
              assert match, key
              return match[1].strip()

          rofi = "${lib.getExe rofi}"
          Path("invalid.rasi").write_text("* { broken syntax")
          assert subprocess.run([rofi, "-rasi-validate", "invalid.rasi"]).returncode != 0
          palette = json.loads(Path("${(self.lib.catppuccinSources pkgs).palette}/palette.json").read_text())
          for package, flavor in (("${rofi}", "mocha"), ("${light}", "latte")):
              exe = package + "/bin/rofi"
              dump(exe, "-rasi-validate", package + "/rofi-theme.rasi")
              theme = dump(exe, "-dump-theme").split("}", 1)[0]
              background = property_value(theme, "background")
              if ref := re.fullmatch(r"var\((\w+)\)", background):
                  background = property_value(theme, ref[1])
              rgb = palette[flavor]["colors"]["base"]["rgb"]
              assert list(map(int, re.findall(r"\d+", background)))[:3] == [rgb["r"], rgb["g"], rgb["b"]], background

          for terminal in ("alacritty", "foot"):
              config = dump(rofi, "-terminal", terminal, "-dump-config")
              assert json.loads(property_value(config, "terminal")) == terminal
          PY
          touch "$out"
        '';
    };
  };
}
