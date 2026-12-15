{
  # Host-local NVMe latency policy, independent of CPU/RCU experiments.
  flake.modules.nixos.neko5-hardware = {config, lib, ...}: {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      # The operator observed a substantially more responsive osu! song
      # selection with Kyber during recording. Keep the kernel's WBT and
      # Kyber latency defaults. Apply only where the scheduler is available.
      services.udev.extraRules = ''
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{queue/scheduler}=="*kyber*", ATTR{queue/scheduler}="kyber"
      '';
    };
  };
}
