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
    runtime = self.lib.splitcastRuntime pkgs;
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
      splitcast-runtime = pkgs.runCommand "splitcast-runtime" {} ''
        grep -Fx 'KillMode=control-group' ${production.unitFile}
        grep -Fx 'WorkingDirectory=/home/fixture' ${production.unitFile}
        grep -Fx 'ExecStopPost=${production.unit.Service.ExecStopPost}' ${production.unitFile}
        if grep -q '^ExecStop=\|^WantedBy=' ${production.unitFile}; then exit 1; fi
        if ${production.unit.Service.ExecStart} >gate 2>&1; then exit 1; fi
        grep -F 'disabled pending Rust parity' gate
        grep -F -- 'stop --config /run/splitcast/capture.toml' ${capture.unit.Service.ExecStop}
        grep -F -- 'cleanup --config /run/splitcast/capture.toml' ${capture.unit.Service.ExecStopPost}
        grep -F ${lib.escapeShellArg peerHost} ${production.generated}
        grep -F '~/.config/splitcast/production.token' ${production.generated}
        touch "$out"
      '';
    };
  };
}
