{
  pkgs,
  module,
  nixPackage,
}:
pkgs.testers.runNixOSTest {
  name = "neko7-mcp-lifecycle";
  nodes.machine = {lib, ...}: {
    imports = [module];
    options.local.features.neko7-mcp.enable = lib.mkEnableOption "isolated MCP fixture";
    config = {
      local.features.neko7-mcp.enable = true;
      networking.nftables.enable = true;
      networking.firewall.enable = true;
      nix.package = nixPackage;
      documentation.enable = false;
      virtualisation.memorySize = 4096;
      virtualisation.cores = 2;
      virtualisation.diskSize = 12288;
      environment.systemPackages = [pkgs.e2fsprogs pkgs.util-linux pkgs.jq pkgs.procps pkgs.python3];
      environment.etc."neko7-origin-test.py".source = ../../../../scripts/test-neko7-mcp-lifecycle.py;
      system.stateVersion = "26.11";
    };
  };
  testScript = ''
    import json
    import shlex
    import textwrap

    machine.wait_for_unit("multi-user.target")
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
    # Re-enqueue the same target implicated in the 26.11 activation failure.
    machine.succeed("systemctl start basic.target")
    # A regular service initializes this on-demand mount after sysinit.
    # It must not also be ordered before local-fs.target.
    mount = machine.succeed("systemd-escape --path --suffix=mount /var/lib/neko7-mcp-root").strip()
    before = machine.succeed("systemctl show -p Before --value " + shlex.quote(mount)).split()
    assert "local-fs.target" not in before, before
    machine.succeed("test -f /var/lib/neko7-mcp-volume/root/legacy-sentinel")
    machine.fail("test -e /var/lib/neko7-mcp-root/legacy-sentinel")
    machine.fail("test -S /var/lib/neko7-mcp-root/nix/var/nix/daemon-socket/socket")
    assert seed_identity() == seed_before

    machine.succeed("test $(systemctl show neko7-mcp.service -p Slice --value) = system-neko7mcp.slice")
    for unit in ("system-neko7mcp.slice", "neko7-mcp.service"):
        for prop in ("TasksMax", "MemoryMax", "MemoryHigh"):
            machine.succeed("test $(systemctl show " + unit + " -p " + prop + " --value) = infinity")

    machine.succeed("systemctl stop " + shlex.quote(mount))
    machine.wait_until_succeeds("test $(systemctl show neko7-mcp-seed.service -p ActiveState --value) = inactive")
    machine.succeed("systemctl start neko7-mcp.service")
    machine.wait_until_succeeds(ready_command, timeout=90)
    assert seed_identity() != seed_before
  '';
}
