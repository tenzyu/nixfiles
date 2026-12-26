"""Boot an isolated ext4 fixture twice, then remove its synthetic identity."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pexpect


def boot(system, disk, log, *, second=False, broken=False, rescue=False):
    args = [
        "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "3072",
        "-nodefaults", "-no-reboot", "-display", "none", "-serial", "stdio",
        "-nic", "none", "-drive", f"file={disk},format=raw,if=virtio",
        "-kernel", str(system / "kernel"), "-initrd", str(system / "initrd"),
        "-append", f"init={system}/init {(system / 'kernel-params').read_text().strip()} systemd.show_status=1",
    ]
    vm = pexpect.spawn("qemu-system-x86_64", args, timeout=100, encoding="utf8", codec_errors="replace")
    vm.logfile_read = log
    try:
        if broken:
            vm.expect(r"Failed to start [^\r\n]*check-state\.service")
            vm.expect_exact("Emergency Mode")
            return
        if rescue:
            vm.expect_exact("rescue login:")
            vm.sendline("root")
            vm.expect_exact("Password:")
            vm.sendline("recovery")
            vm.expect_exact("root@rescue")
            vm.sendline("findmnt -no OPTIONS /root/volume | grep -qw ro && "
                        "test ! -e /root/volume/persist/etc/machine-id && "
                        "test -e /root/volume/home/tenzyu/kept && "
                        "echo RESCUE_$(echo OK) && poweroff")
            vm.expect_exact("RESCUE_OK")
            vm.expect_exact("Power down")
            vm.expect(pexpect.EOF)
            return
        vm.expect_exact("trial login:")
        vm.sendline("tenzyu")
        vm.expect_exact("Password:")
        vm.sendline("trial")
        vm.expect_exact("tenzyu@trial")
        checks = [
            "test $(id -u) = 0",
            "test $(cat /etc/machine-id) = 11111111111111111111111111111111",
            "test $(findmnt -no FSTYPE /) = tmpfs",
            "test $(findmnt -no FSTYPE /tmp) = ext4",
            "test $(stat -c %a /tmp) = 1777",
            "test $(stat -c %a /root) = 700",
            "test $(stat -c %a /persist) = 700",
            "test -s /persist/var/lib/systemd/random-seed",
            "test ! -e /tmp/obsolete",
            "test ! -e /transient",
            "test ! -e /tmp/load",
            "systemctl is-active sshd",
            "systemctl is-system-running --wait",
            "df -B1 / /tmp",
        ]
        if second:
            checks += ["test -e /home/tenzyu/kept", "test -e /persist/kept", "ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | cmp - /persist/fingerprint"]
        else:
            checks += [
                "touch /transient /home/tenzyu/kept /persist/kept",
                "ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub > /persist/fingerprint",
                "dd if=/dev/zero of=/tmp/load bs=1M count=600 status=none",
                "df -B1 / /tmp",
                "/run/current-system/bin/switch-to-configuration test",
                "test -e /transient && test -e /tmp/load || exit 1",
            ]
        vm.sendline("echo trial | sudo -S bash -ec '" + "; ".join(checks) + "; echo STATE_$(echo OK); poweroff'")
        vm.expect_exact("STATE_OK")
        vm.expect_exact("Power down")
        vm.expect(pexpect.EOF)
    finally:
        vm.close(force=True)


def main():
    system = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as scratch:
        os.chdir(scratch)
        subprocess.run(["bash", sys.argv[2], sys.argv[3]], check=True)
        disk = Path("trial.img")
        boot(system, disk, sys.stdout)
        boot(system, disk, sys.stdout, second=True)
        subprocess.run(["debugfs", "-w", "-R", "unlink /persist/etc/machine-id", disk], check=True)
        boot(system, disk, sys.stdout, broken=True)
        boot((system / "specialisation/neko5-rescue").resolve(), disk, sys.stdout, rescue=True)
        print("PASS")


if __name__ == "__main__":
    main()
