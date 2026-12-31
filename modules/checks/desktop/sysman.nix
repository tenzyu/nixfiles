{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) hm;
    configFile = hm.xdg.configFile."sysman/config.toml".source;
    startCollector = lib.head hm.systemd.user.services.sysmand.Service.ExecStart;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      sysman-config = pkgs.runCommand "sysman-config" {nativeBuildInputs = [pkgs.jq];} ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config"
        export XDG_DATA_HOME="$TMPDIR/data" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME"

        timeout 30 ${startCollector} --once > defaults.jsonl
        jq -se '.[0].config.general == {interval: 2, fsync: true}' defaults.jsonl
        test ! -e "$XDG_CONFIG_HOME"

        mkdir -p "$XDG_CONFIG_HOME/sysman"
        ln -s ${configFile} "$XDG_CONFIG_HOME/sysman/config.toml"
        chmod a-w "$XDG_CONFIG_HOME/sysman"
        timeout 30 ${startCollector} --once > configured.jsonl
        jq -se '
          map(.type) == ["meta", "sample"] and
          .[0].config.general == {interval: 5, fsync: false} and
          .[0].modules.processes.interval_s == 15 and
          .[0].modules.cgroups.interval_s == 15 and
          .[0].modules.hwmon.interval_s == 30
        ' configured.jsonl
        test ! -e "$XDG_DATA_HOME"
        test ! -e "$XDG_RUNTIME_DIR"
        touch "$out"
      '';
    };
  };
}
