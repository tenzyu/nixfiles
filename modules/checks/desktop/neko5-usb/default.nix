{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = self.nixosConfigurations.neko5.config;
    usbPolicy =
      lib.findFirst (p: lib.getName p == "neko5-usb-policy")
      (throw "Missing neko5 USB reliability policy")
      primary.environment.systemPackages;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      usb-policy-isolation =
        lib.all (host:
          !(host.config.systemd.services ? neko5-usb-policy)
          && !(lib.hasInfix "neko5-usb-policy" host.config.services.udev.extraRules))
        (lib.attrValues (removeAttrs hosts ["neko5"]));
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-usb-policy =
        pkgs.runCommand "neko5-usb-policy-test" {
          nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.systemd];
        } ''
          bash ${./_fixtures/test-neko5-usb-policy.sh} ${lib.getExe usbPolicy}
          udevadm verify --resolve-names=late --no-style ${pkgs.writeText "99-neko5-usb-policy.rules" primary.services.udev.extraRules}
          touch "$out"
        '';

      # The fixture exercises boot/switch reconciliation and late hub bind,
      # using the exact executable installed by the host module.
      neko5-ucsi-recovery =
        pkgs.runCommand "neko5-ucsi-recovery-test" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${./_fixtures/test-ucsi-recovery.py} ${../../../features/ucsi-recovery/_assets/neko5-ucsi-recover.py}
          touch "$out"
        '';
    };
  };
}
