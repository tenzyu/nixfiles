{
  inputs,
  self,
  ...
}: {
  perSystem = {
    system,
    lib,
    pkgs,
    ...
  }: let
    package =
      (pkgs.writeShellScriptBin "splitcast" ''
        printf '%s\n' "$@" > "$TMPDIR/invocation"
      '')
      // {
        inherit (inputs.splitcast.packages.${system}.default) example;
        obs = pkgs.writeShellScriptBin "obs" "exit 1";
        rnnoise = pkgs.runCommand "noise-filter" {} "mkdir -p $out";
      };
    runtime = args: self.lib.splitcastRuntime pkgs (args // {inherit package;});
    peerHost = "peer.example.invalid";
    capture = runtime {
      role = "capture";
      homeDirectory = "/home/fixture";
      rustCandidate = true;
      configFile = "/run/splitcast/capture.toml";
    };
    production = runtime {
      role = "production";
      homeDirectory = "/home/fixture";
      settings.peer.ssh_host = peerHost;
    };
  in {
    deferredChecks = lib.optionalAttrs (inputs.splitcast.checks ? ${system}) {
      splitcast-configs.runBy = "on-demand";
      splitcast-configs.reason = "Upstream SplitCast binary selfcheck and configuration validation";
      splitcast-configs.check = inputs.splitcast.checks.${system}.configs;
    };
    checks = lib.optionalAttrs (inputs.splitcast.packages ? ${system}) {
      splitcast-runtime = pkgs.runCommand "splitcast-runtime" {nativeBuildInputs = [pkgs.python3];} ''
        python3 - <<'PY'
        import configparser
        from pathlib import Path
        import subprocess
        import tomllib

        def service(path):
            unit = configparser.ConfigParser(interpolation=None)
            unit.optionxform = str
            unit.read(path)
            assert not unit.get("Install", "WantedBy", fallback="")
            service = unit["Service"]
            assert service["KillMode"] == "control-group"
            assert service["WorkingDirectory"] == "/home/fixture"
            return service

        invocation = Path("invocation")

        def run(command, action, config):
            invocation.unlink(missing_ok=True)
            subprocess.run([command], check=True)
            assert invocation.read_text().splitlines() == [action, "--config", config]

        production = service("${production.unitFile}")
        assert "ExecStop" not in production
        gate = subprocess.run([production["ExecStart"]], capture_output=True, text=True)
        assert gate.returncode != 0 and "disabled pending Rust parity" in gate.stderr
        assert not invocation.exists()
        generated = "${production.generated}"
        run(production["ExecStopPost"], "cleanup", generated)
        config = tomllib.loads(Path(generated).read_text())
        assert config["role"] == "production"
        assert config["peer"]["ssh_host"] == "${peerHost}"
        assert config["peer"]["token_file"] == "~/.config/splitcast/production.token"
        assert config["obs"]["binary"] == "${package.obs}/bin/obs"
        assert config["audio"]["rnnoise_plugin"] == "${package.rnnoise}/lib/ladspa/librnnoise_ladspa.so"

        capture = service("${capture.unitFile}")
        for key, action in (("ExecStart", "agent"), ("ExecStop", "stop"), ("ExecStopPost", "cleanup")):
            run(capture[key], action, "/run/splitcast/capture.toml")
        PY
        touch "$out"
      '';
    };
  };
}
