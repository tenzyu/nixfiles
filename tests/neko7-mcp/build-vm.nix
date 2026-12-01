{pkgs, module, nixPackage}:
pkgs.testers.runNixOSTest {
  name = "neko7-mcp-build";
  nodes.machine = {lib, ...}: {
    imports = [module];
    options.local.features.neko7-mcp.enable = lib.mkEnableOption "isolated MCP fixture";
    config = {
      local.features.neko7-mcp.enable = true;
      networking.nftables.enable = true;
      networking.firewall.enable = true;
      nix.package = nixPackage;
      virtualisation.memorySize = 4096;
      virtualisation.cores = 2;
      virtualisation.diskSize = 8192;
      environment.systemPackages = [pkgs.e2fsprogs pkgs.util-linux pkgs.jq pkgs.procps];
      system.stateVersion = "26.05";
    };
  };
  testScript = {nodes, ...}: let
    cli = pkgs.lib.removeSuffix " worker" nodes.machine.systemd.services.neko7-mcp-build.serviceConfig.ExecStart;
    execCli = pkgs.lib.removeSuffix " worker" nodes.machine.systemd.services.neko7-mcp-exec.serviceConfig.ExecStart;
  in ''
    import json
    import shlex
    import textwrap

    machine.wait_for_unit("multi-user.target")
    machine.succeed(textwrap.dedent("""
      truncate -s 4G /var/lib/neko7-mcp-storage.img
      mkfs.ext4 -q -F /var/lib/neko7-mcp-storage.img
      mkdir -p /mnt/mcp-fixture
      mount -o loop,nosuid,nodev /var/lib/neko7-mcp-storage.img /mnt/mcp-fixture
      mkdir -p /mnt/mcp-fixture/root
      echo retained > /mnt/mcp-fixture/root/legacy-sentinel
      install -d -m 0700 -o neko7-mcp -g neko7-mcp /mnt/mcp-fixture/home
      umount /mnt/mcp-fixture
      install -d -m 0700 /var/lib/neko7-mcp-credentials
      printf '%s' fixture-bearer > /var/lib/neko7-mcp-credentials/bearer
      chmod 0400 /var/lib/neko7-mcp-credentials/bearer
      systemctl start neko7-mcp.service
    """))
    machine.wait_for_unit("neko7-mcp.service")
    machine.wait_for_unit("neko7-mcp-build.path")
    # systemd can ignore an overlong PathExistsGlob without failing the unit.
    watched = machine.succeed("systemctl show -p Paths --value neko7-mcp-build.path")
    assert "PathExistsGlob" in watched and "/pending/" in watched, watched
    # A regular service initializes this on-demand mount after sysinit.
    # It must not also be ordered before local-fs.target.
    mount = machine.succeed("systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root").strip()
    before = machine.succeed("systemctl show -p Before --value " + shlex.quote(mount)).split()
    assert "local-fs.target" not in before, before
    machine.succeed("test -f /var/lib/neko7-mcp-volume/root/legacy-sentinel")
    machine.fail("test -e /var/lib/neko7-mcp-root/legacy-sentinel")
    machine.succeed(textwrap.dedent("""
      install -d -m 0700 -o neko7-mcp -g neko7-mcp /var/lib/neko7-mcp/fixture
      touch /var/lib/neko7-mcp/fixture/visible
      cat > /var/lib/neko7-mcp/fixture/flake.nix <<'EOF'
      {
        outputs = { self }: let
          mk = name: command: builtins.derivation {
            inherit name;
            system = "x86_64-linux";
            builder = "/bin/sh";
            args = [ "-eu" "-c" command ];
          };
        in {
          packages.x86_64-linux = {
            good = mk "sandbox-good" "test ! -e /var/lib/neko7-mcp/fixture/visible; test \\"$$\\" = 1; printf hermetic > \\"$out\\"";
            bad = mk "sandbox-bad" "exit 7";
            hold = mk "sandbox-hold" "echo started; while :; do :; done";
          };
        };
      }
      EOF
      chown -R neko7-mcp:neko7-mcp /var/lib/neko7-mcp/fixture
    """))

    def client(*args):
        command = " ".join(shlex.quote(arg) for arg in args)
        return machine.succeed(
            "cd /var/lib/neko7-mcp/fixture && "
            "runuser -u neko7-mcp -- env HOME=/var/lib/neko7-mcp "
            "${cli} " + command
        ).strip()

    def wait_phase(job, expected, kind, read_status):
        directory = "/var/lib/neko7-mcp/.local/state/neko7-" + kind + "/jobs/" + job
        predicate = '.state == "' + expected + '" or (.state | IN("succeeded", "failed", "cancelled", "interrupted"))'
        try:
            machine.wait_until_succeeds(
                "jq -e " + shlex.quote(predicate) + " " + shlex.quote(directory + "/status.json"),
                timeout=90,
            )
            record = json.loads(read_status("status", job))
            assert record["state"] == expected, record
            return record
        except Exception:
            _, diagnostics = machine.execute(
                "cd " + shlex.quote(directory) +
                " && for file in status.json build.log stdout.log stderr.log; do "
                "if test -f \"$file\"; then echo \"=== $file ===\"; tail -n 80 \"$file\"; fi; done"
            )
            print(diagnostics)
            raise

    def phase(job, expected):
        return wait_phase(job, expected, "build", client)

    good = client("submit", ".#good")
    phase(good, "succeeded")
    job_dir = "/var/lib/neko7-mcp/.local/state/neko7-build/jobs/" + good
    machine.succeed("test \"$(cat /var/lib/neko7-mcp-root$(readlink " + job_dir + "/result))\" = hermetic")

    bad = client("submit", ".#bad")
    assert phase(bad, "failed")["exitCode"] != 0

    hold = client("submit", ".#hold")
    phase(hold, "running")
    machine.wait_until_succeeds("grep -q started /var/lib/neko7-mcp/.local/state/neko7-build/jobs/" + hold + "/build.log")
    machine.succeed("systemctl stop neko7-mcp.service")
    machine.succeed("systemctl is-active neko7-mcp-build.path")
    assert json.loads(client("status", hold))["state"] == "running"
    machine.succeed("systemctl start neko7-mcp.service")
    assert json.loads(client("status", hold))["state"] == "running"
    client("cancel", hold)
    phase(hold, "cancelled")
    machine.wait_until_succeeds("test $(systemctl show neko7-mcp-build.service -p ActiveState --value) = inactive")
    machine.succeed("test $(systemctl show neko7-mcp-build.service -p MainPID --value) = 0")

    interrupted = client("submit", ".#hold")
    phase(interrupted, "running")
    machine.wait_until_succeeds("grep -q started /var/lib/neko7-mcp/.local/state/neko7-build/jobs/" + interrupted + "/build.log")
    machine.succeed("systemctl stop neko7-mcp-build.service")
    phase(interrupted, "interrupted")
    machine.succeed("test ! -e /var/lib/neko7-mcp/.local/state/neko7-build/active")

    machine.wait_for_unit("neko7-mcp-exec.path")
    watched = machine.succeed("systemctl show -p Paths --value neko7-mcp-exec.path")
    assert "/neko7-exec/pending/" in watched, watched

    def exec_client(*args):
        command = " ".join(shlex.quote(arg) for arg in args)
        return machine.succeed(
            "cd /var/lib/neko7-mcp/fixture && "
            "runuser -u neko7-mcp -- env HOME=/var/lib/neko7-mcp "
            "${execCli} " + command
        ).strip()

    def exec_phase(job, expected):
        return wait_phase(job, expected, "exec", exec_client)

    good_exec = exec_client("submit", "--", "/bin/bash", "-c", "printf '日本語'; printf 'stderr' >&2; exit 17")
    assert exec_phase(good_exec, "failed")["exitCode"] == 17
    assert exec_client("logs", good_exec) == "日本語"
    assert exec_client("logs", good_exec, "--stream", "stderr") == "stderr"

    long_exec = exec_client("submit", "--", "/bin/bash", "-c", "printf ready; sleep 60")
    exec_phase(long_exec, "running")
    machine.wait_until_succeeds("grep -q ready /var/lib/neko7-mcp/.local/state/neko7-exec/jobs/" + long_exec + "/stdout.log")
    machine.succeed("systemctl stop neko7-mcp.service")
    assert json.loads(exec_client("status", long_exec))["state"] == "running"
    machine.succeed("systemctl start neko7-mcp.service")
    exec_client("cancel", long_exec)
    exec_phase(long_exec, "cancelled")
    machine.wait_until_succeeds("test $(systemctl show neko7-mcp-exec.service -p ActiveState --value) = inactive")
    machine.succeed("test $(systemctl show neko7-mcp-exec.service -p MainPID --value) = 0")

    interrupted_exec = exec_client("submit", "--", "/bin/bash", "-c", "sleep 60")
    exec_phase(interrupted_exec, "running")
    machine.succeed("systemctl stop neko7-mcp-exec.service")
    exec_phase(interrupted_exec, "interrupted")
    machine.succeed("test ! -e /var/lib/neko7-mcp/.local/state/neko7-exec/active")
    machine.succeed("test $(systemctl show neko7-mcp-exec.service -p Slice --value) = system-neko7mcp.slice")
    machine.succeed("test $(systemctl show neko7-mcp-exec.service -p RestrictNamespaces --value) = yes")

    machine.succeed("test $(systemctl show neko7-mcp.service -p Slice --value) = system-neko7mcp.slice")
    machine.succeed("test $(systemctl show neko7-mcp-build.service -p Slice --value) = system-neko7mcp.slice")
    machine.succeed("test $(systemctl show system-neko7mcp.slice -p TasksMax --value) = 4096")
    machine.succeed("test $(systemctl show system-neko7mcp.slice -p MemoryMax --value) = 17179869184")
    machine.succeed("test $(systemctl show system-neko7mcp.slice -p MemoryHigh --value) = 8589934592")
    machine.succeed("test $(systemctl show neko7-mcp.service -p TasksMax --value) = 2048")
    machine.succeed("test $(systemctl show neko7-mcp.service -p MemoryMax --value) = 8589934592")
    machine.succeed("systemctl show neko7-mcp.service -p Environment --value | grep -w NEKO7_MCP_MAX_SESSIONS=64")
  '';
}
