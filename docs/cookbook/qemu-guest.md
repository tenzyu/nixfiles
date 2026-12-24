# QEMU guest capability on neko7

Exercise [the guest profile](../../modules/50-features/virtualization/qemu-guest-profile.nix) with `nix build -L --no-link .#checks.x86_64-linux.framework.suites.configurations`.

Verify the running guest-agent handshake with the hypervisor separately. Do not change persistent state or reboot without approval.
