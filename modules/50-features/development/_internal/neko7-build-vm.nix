{
  pkgs,
  module,
  nixPackage,
}:
pkgs.testers.runNixOSTest {
  name = "neko7-mcp-build";
  nodes.machine = {
    config,
    lib,
    ...
  }: {
    imports = [module];
    options.local.features.neko7-mcp.enable = lib.mkEnableOption "isolated MCP fixture";
    config = {
      local.features.neko7-mcp.enable = true;
      networking.nftables.enable = true;
      networking.firewall.enable = true;
      nix.package = nixPackage;
      virtualisation.memorySize = 4096;
      virtualisation.cores = 2;
      virtualisation.diskSize = 12288;
      environment.systemPackages = [pkgs.e2fsprogs pkgs.util-linux pkgs.jq pkgs.procps pkgs.python3];
      # systemd-analyze 262 needs /run/systemd; exercise its transaction
      # solver inside the VM, rather than relaxing the Nix build sandbox.
      environment.etc."neko7-ordering-test.py".source = ./test-neko7-ordering.py;
      environment.etc."neko7-origin-test.py".source = ../../../../scripts/test-neko7-mcp-lifecycle.py;
      environment.etc."neko7-watchers.json".text = builtins.toJSON (lib.genAttrs
        (lib.filter (name: lib.hasPrefix "neko7-mcp-" name && lib.hasSuffix ".path" name)
          config.systemd.services.neko7-mcp.requires)
        (name: config.systemd.units.${name}.text));
      system.stateVersion = "26.11";
    };
  };
  testScript = {nodes, ...}: let
    python = pkgs.python3;
    admissionModel = ./Admission.tla;
    admissionCfg = ./Admission.cfg;
    cli = pkgs.lib.removeSuffix " worker" nodes.machine.systemd.services.neko7-mcp-build.serviceConfig.ExecStart;
    execCli = pkgs.lib.removeSuffix " worker" nodes.machine.systemd.services.neko7-mcp-exec.serviceConfig.ExecStart;
  in ''
    import json
    import shlex
    import textwrap

    machine.wait_for_unit("multi-user.target")
    machine.succeed("python3 /etc/neko7-ordering-test.py /etc/neko7-watchers.json ${nodes.machine.systemd.package}/bin/systemd-analyze ${pkgs.coreutils}/bin/true")
    machine.succeed(textwrap.dedent("""
      truncate -s 6G /var/lib/neko7-mcp-storage.img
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
    # Readiness is a real authenticated MCP handshake, not systemd active
    # (Type=simple) or an executable's mutable Linux comm field.
    ready_probe = textwrap.dedent("""
        import runpy
        from pathlib import Path
        MCP = runpy.run_path('/etc/neko7-origin-test.py')['MCP']
        client = MCP('http://10.254.0.1:18788/mcp',
                     Path('/var/lib/neko7-mcp-credentials/bearer').read_text().strip())
        client.open()
    """)
    ready_command = "python3 -c " + shlex.quote(ready_probe)
    def backend_identity():
        parent = machine.succeed("systemctl show neko7-mcp.service -p MainPID --value").strip()
        assert int(parent) > 0, parent
        # Direct parent/child relationship is the stdio transport contract.
        # Node 24 reports comm=MainThread; comm is not executable identity.
        children = machine.succeed("pgrep -P " + parent).split()
        assert len(children) == 1, (parent, children)
        return parent, children[0]

    machine.wait_until_succeeds(ready_command, timeout=90)
    before_listener, before_backend = backend_identity()
    def seed_identity():
        unit = "neko7-mcp-seed.service"
        assert machine.succeed("systemctl show -p SubState --value " + unit).strip() == "exited"
        identity = machine.succeed("systemctl show -p InvocationID --value " + unit).strip()
        assert identity and identity != "0" * 32
        return identity

    seed_before = seed_identity()
    machine.succeed("python3 /etc/neko7-origin-test.py --endpoint http://10.254.0.1:18788/mcp --bearer-file /var/lib/neko7-mcp-credentials/bearer --count 20 --parallel 4 --churn 128 --output /tmp/neko7-origin.json")
    report = json.loads(machine.succeed("cat /tmp/neko7-origin.json"))
    assert report["ok"] and report["stateless"] and report["abandoned_initializations"] == 128
    assert backend_identity() == (before_listener, before_backend), "HTTP initialization changed the backend process"
    # Backend death must restart the service, not merely replace the child.
    machine.succeed("kill -KILL " + before_backend)
    machine.wait_until_succeeds("p=$(systemctl show neko7-mcp.service -p MainPID --value); test $p -gt 0 && test $p != " + before_listener, timeout=90)
    machine.wait_until_succeeds(ready_command, timeout=90)
    after_listener, after_backend = backend_identity()
    assert after_listener != before_listener and after_backend != before_backend
    machine.fail("test -d /proc/" + before_listener)
    machine.fail("test -d /proc/" + before_backend)
    # Check the effective dependency graph, not only successful startup:
    # systemd may silently delete a job to break an ordering cycle.
    for unit in json.loads(machine.succeed("cat /etc/neko7-watchers.json")):
        machine.wait_for_unit(unit)
        def properties(name):
            return machine.succeed("systemctl show -p " + name + " --value " + unit).split()
        assert properties("DefaultDependencies") == ["no"], unit
        assert "paths.target" not in properties("Before"), unit
        assert "shutdown.target" in properties("Before"), unit
        assert "shutdown.target" in properties("Conflicts"), unit
        assert "neko7-mcp-seed.service" in properties("After"), unit
        assert "neko7-mcp-seed.service" in properties("Requires"), unit
        assert "sysinit.target" in properties("Requires"), unit
    # Re-enqueue the same target implicated in the 26.11 activation failure.
    machine.succeed("systemctl start basic.target")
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

    # These jobs execute in newly created systemd network namespaces, not
    # the host or the existing listener namespace.
    def profile_client(profile, *args):
        command = " ".join(shlex.quote(arg) for arg in ( "--profile", profile, *args))
        return machine.succeed(
            "cd /var/lib/neko7-mcp/fixture && "
            "runuser -u neko7-mcp -- env HOME=/var/lib/neko7-mcp "
            "${execCli} " + command
        ).strip()

    def profile_phase(profile, job, expected):
        return wait_phase(job, expected, "exec-" + profile,
                          lambda *args: profile_client(profile, *args))

    for profile in ("loopback", "benchmark"):
        unit = "neko7-mcp-exec-" + profile
        machine.wait_for_unit(unit + ".path")
        for property, expected in (
            ("PrivateNetwork", "yes"), ("PrivateDevices", "yes"),
            ("RestrictNamespaces", "yes"), ("NoNewPrivileges", "yes"),
            ("CapabilityBoundingSet", ""), ("Slice", "system-neko7mcp.slice"),
            ("SocketBindDeny", ""),
        ):
            actual = machine.succeed("systemctl show -p " + property + " --value " + unit + ".service").strip()
            assert actual == expected, (unit, property, actual)
    # Host-local TCP listener is deliberately NOT reachable from the
    # loopback namespace, even though its own loopback TCP bind succeeds.
    machine.succeed("systemd-run --unit=fixture-host-listener ${python}/bin/python3 -u -c " +
                    shlex.quote("import socket,time; s=socket.socket(); s.bind(('127.0.0.1',39093)); s.listen(); print('ready'); time.sleep(180)"))
    machine.wait_until_succeeds("journalctl -u fixture-host-listener --no-pager | grep -w ready")
    probe = textwrap.dedent("""
        import errno, socket
        from pathlib import Path
        # /proc/net/dev describes the calling process's network namespace.
        # if_nameindex() may use AF_NETLINK, which this profile deliberately forbids.
        interfaces = {
            line.split(':', 1)[0].strip()
            for line in Path('/proc/net/dev').read_text().splitlines()[2:]
            if ':' in line
        }
        assert interfaces == {'lo'}, interfaces
        for family, address in ((socket.AF_INET, '127.0.0.1'), (socket.AF_INET6, '::1')):
            for kind in (socket.SOCK_STREAM, socket.SOCK_DGRAM):
                with socket.socket(family, kind) as server, socket.socket(family, kind) as client:
                    server.settimeout(2)
                    client.settimeout(2)
                    server.bind((address, 0))
                    if kind == socket.SOCK_STREAM:
                        server.listen()
                        client.connect(server.getsockname())
                        conn, _ = server.accept()
                        with conn:
                            client.sendall(b'ping')
                            assert conn.recv(4) == b'ping'
                            conn.sendall(b'pong')
                            assert client.recv(4) == b'pong'
                    else:
                        client.sendto(b'ping', server.getsockname())
                        data, peer = server.recvfrom(4)
                        assert data == b'ping'
                        server.sendto(b'pong', peer)
                        assert client.recvfrom(4)[0] == b'pong'
        try:
            socket.create_connection(('127.0.0.1', 39093), timeout=1)
        except OSError as e:
            assert e.errno == errno.ECONNREFUSED, e
        else:
            raise AssertionError('host loopback reached')
        print('tcp udp v4 v6 isolated')
    """)
    loop = profile_client("loopback", "submit", "--", "python3", "-c", probe)
    assert profile_phase("loopback", loop, "succeeded")["exitCode"] == 0
    assert profile_client("loopback", "logs", loop) == "tcp udp v4 v6 isolated"
    machine.succeed("systemctl stop fixture-host-listener")

    # Existing worker policy is unchanged. The isolated profile is not
    # a way to make the ordinary listener's socket bind succeed.
    blocked = exec_client("submit", "--", "python3", "-c",
                          "import socket; socket.socket().bind(('127.0.0.1',0))")
    assert exec_phase(blocked, "failed")["exitCode"] != 0

    # Run the pinned TLC wrapper inside the actual seeded runtime.
    machine.succeed("cp ${admissionModel} /var/lib/neko7-mcp/fixture/Admission.tla; "
                    "cp ${admissionCfg} /var/lib/neko7-mcp/fixture/Admission.cfg; "
                    "chown neko7-mcp:neko7-mcp /var/lib/neko7-mcp/fixture/Admission.*")
    formal = profile_client("loopback", "submit", "--", "env", "JAVA_TOOL_OPTIONS=-Xmx512m", "tlc", "-workers", "1", "-config", "Admission.cfg", "Admission.tla")
    assert profile_phase("loopback", formal, "succeeded")["exitCode"] == 0
    assert "No error has been found" in profile_client("loopback", "logs", formal)
    caps = json.loads(exec_client("capabilities"))
    for name in ("jq", "taskset", "time", "hyperfine", "strace", "file", "ip", "tlc"):
        assert caps["runtimes"][name] is not None, (name, caps)

    # Build and benchmark exclude one another even across cancellation and
    # the systemd process-tree cleanup interval.
    hold = client("submit", ".#hold")
    phase(hold, "running")
    machine.wait_until_succeeds("grep -q started /var/lib/neko7-mcp/.local/state/neko7-build/jobs/" + hold + "/build.log")
    bench = profile_client("benchmark", "submit", "--", "python3", "-u", "-c",
                           "import os,time; print(sorted(os.sched_getaffinity(0)),flush=True); time.sleep(60)")
    machine.wait_until_succeeds("systemctl is-active neko7-mcp-exec-benchmark.service || test $(systemctl show neko7-mcp-exec-benchmark.service -p ActiveState --value) = activating")
    assert json.loads(profile_client("benchmark", "status", bench))["state"] == "queued"
    client("cancel", hold)
    phase(hold, "cancelled")
    profile_phase("benchmark", bench, "running")
    machine.wait_until_succeeds("test -s /var/lib/neko7-mcp/.local/state/neko7-exec-benchmark/jobs/" + bench + "/stdout.log")
    cpus = json.loads(profile_client("benchmark", "logs", bench))
    assert len(cpus) == 1, cpus
    affinity = json.loads(machine.succeed("cat /var/lib/neko7-mcp/.local/state/neko7-exec-benchmark/jobs/" + bench + "/affinity.json"))
    assert cpus == [affinity["cpu"]]
    batch = json.loads(client("submit-batch", "--id", "a"*32, ".#good", ".#bad"))
    assert len(batch["jobs"]) == 2
    assert all(j["state"] == "queued" for j in json.loads(client("batch-status", batch["id"]))["jobs"])
    # Stop benchmark worker, not the host MCP service. Its cleanup must
    # unblock build admission and record interruption rather than success.
    machine.succeed("systemctl stop neko7-mcp-exec-benchmark.service")
    profile_phase("benchmark", bench, "interrupted")
    phase(batch["jobs"][0], "succeeded")
    phase(batch["jobs"][1], "failed")
    assert json.loads(client("submit-batch", "--id", "a"*32, ".#good", ".#bad")) == batch
    assert [j["state"] for j in json.loads(client("batch-status", batch["id"]))["jobs"]] == ["succeeded", "failed"]

    # The entire sequence has many listener/worker starts within the
    # default systemd rate-limit window. None must re-run provisioning.
    assert seed_identity() == seed_before

    machine.succeed("test $(systemctl show neko7-mcp.service -p Slice --value) = system-neko7mcp.slice")
    machine.succeed("test $(systemctl show neko7-mcp-build.service -p Slice --value) = system-neko7mcp.slice")
    for unit in ("system-neko7mcp.slice", "neko7-mcp.service"):
        for prop in ("TasksMax", "MemoryMax", "MemoryHigh"):
            machine.succeed("test $(systemctl show " + unit + " -p " + prop + " --value) = infinity")

    # All fixture jobs are terminal. Losing the bind mount invalidates
    # readiness; reactivation must seed the mounted store again.
    machine.succeed("systemctl stop " + shlex.quote(mount))
    machine.wait_until_succeeds("test $(systemctl show neko7-mcp-seed.service -p ActiveState --value) = inactive")
    machine.succeed("systemctl start neko7-mcp.service")
    machine.wait_until_succeeds(ready_command, timeout=90)
    assert seed_identity() != seed_before
    assert json.loads(client("status", good))["state"] == "succeeded"
  '';
}
