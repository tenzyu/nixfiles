"""Exercise two Btrfs boots, missing identity and offline recovery."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

import pexpect


def boot(system, disk, log, scenario):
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
        if scenario == "emergency":
            vm.expect(r"Failed to start [^\r\n]*check-state\.service")
            vm.expect_exact("Emergency Mode")
            return
        if scenario == "rescue":
            vm.expect_exact("rescue login:")
            vm.sendline("root")
            vm.expect_exact("Password:")
            vm.sendline("recovery")
            vm.expect_exact("root@rescue")
            vm.sendline("findmnt -no OPTIONS -T /nix/store | grep -qw ro && "
                        "test ! -e /root/volume/@persist/etc/machine-id && "
                        "test $(cat /root/volume/home/tenzyu/kept) = original && "
                        "cp /root/volume/home/tenzyu/kept /run/recovered && test $(cat /run/recovered) = original && "
                        "test $(btrfs subvolume list -o /root/volume | wc -l) = 4 && "
                        "echo RESCUE_$(echo OK) && poweroff")
            vm.expect_exact("RESCUE_OK")
            vm.expect_exact("Power down")
            vm.expect(pexpect.EOF)
            return
        vm.expect_exact("state-vm login:")
        vm.sendline("tenzyu")
        vm.expect_exact("Password:")
        vm.sendline("login")
        vm.expect_exact("tenzyu@state-vm")
        if scenario == "reboot":
            vm.sendline("test ! -e discard && test $(cat .local/share/example/kept) = saved && echo USER_$(echo OK)")
        else:
            vm.sendline("test $(cat .local/share/example/kept) = original && echo saved > .local/share/example/kept && echo temporary > discard && echo USER_$(echo OK)")
        vm.expect_exact("USER_OK")
        checks = [
            "test $(id -u) = 0",
            "test $(cat /etc/machine-id) = 11111111111111111111111111111111",
            "test $(findmnt -no FSTYPE /) = btrfs",
            "test $(findmnt -no FSTYPE -T /tmp) = btrfs",
            "test ! -e /home/tenzyu/kept",
            "test /home/tenzyu/.local/share/example -ef /persist/home/tenzyu/.local/share/example",
            "for dir in / /home/tenzyu /tmp /nix/store /persist; do findmnt -no OPTIONS -T $dir | grep -qw compress=zstd:1; done",
            "test $(stat -c %a /tmp) = 1777",
            "test $(stat -c %a /root) = 700",
            "test $(stat -c %a /persist) = 700",
            "test -s /persist/var/lib/systemd/random-seed",
            "test /var/lib/example -ef /persist/var/lib/example",
            "test $(stat -c %a /var/lib/example) = 700",
            "persist > /run/report",
            'grep -E "^active +login +.*/persist/etc/login.yaml" /run/report',
            'grep -E "^unclaimed +.*/persist/unused" /run/report',
            "test $(cat /home/tenzyu/.nixfiles/flake.nix) = staged",
            "test ! -e /transient",
            "test ! -e /tmp/load",
            "systemctl is-active sshd",
            "systemctl is-system-running --wait",
            "df -B1 / /tmp",
        ]
        if scenario == "reboot":
            checks += ["ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | cmp - /persist/fingerprint"]
            checks.append("rm /persist/etc/machine-id")
        else:
            checks += [
                "touch /transient",
                "ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub > /persist/fingerprint",
                "dd if=/dev/zero of=/tmp/load bs=1M count=600 status=none",
                "df -B1 / /tmp",
                "mv /etc/neko5-state-layout /etc/layout.saved",
                "echo different > /etc/neko5-state-layout",
                "if /run/current-system/bin/switch-to-configuration test > /run/attempt 2>&1; then exit 1; fi",
                'grep -F "Storage layout changed" /run/attempt',
                "test $(cat /etc/neko5-state-layout) = different",
                "test $(cat /home/tenzyu/discard) = temporary",
                "mv -f /etc/layout.saved /etc/neko5-state-layout",
                "PATH=/nonexistent /run/current-system/bin/switch-to-configuration switch",
                "test -e /transient && test -e /tmp/load || exit 1",
                "test $(cat /home/tenzyu/discard) = temporary",
                "test $(cat /home/tenzyu/.local/share/example/kept) = saved",
            ]
        vm.sendline("echo login | sudo -S bash -ec '" + "; ".join(checks) + "; echo STATE_$(echo OK); poweroff' || echo STATE_$(echo FAILED)")
        if vm.expect_exact(["STATE_OK", "STATE_FAILED"]):
            raise RuntimeError("Guest command failed")
        vm.expect_exact("Power down")
        vm.expect(pexpect.EOF)
    finally:
        vm.close(force=True)


def main():
    system = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as scratch:
        os.chdir(scratch)
        subprocess.run(["bash", sys.argv[2], sys.argv[3]], check=True)
        boot(system, Path("unprepared.img"), sys.stdout, "emergency")
        disk = Path("state.img")
        boot(system, disk, sys.stdout, "initial")
        boot(system, disk, sys.stdout, "reboot")
        boot(system, disk, sys.stdout, "emergency")
        boot((system / "specialisation/neko5-rescue").resolve(), disk, sys.stdout, "rescue")
        print("PASS")


if __name__ == "__main__":
    main()
