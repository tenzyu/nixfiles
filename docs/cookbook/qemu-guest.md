# QEMU guest capability on neko7

The [qemu-guest-profile feature](../../modules/50-features/virtualization/qemu-guest-profile.nix) selects native services.qemuGuest.enable and the Virtio initrd modules for neko7. The host owns the hypervisor device and network topology. The feature is not selected on neko5 or neko6.

Verify the effective options and framework checks. Verify the running guest-agent handshake with the hypervisor separately. Do not change persistent state or reboot without approval.
