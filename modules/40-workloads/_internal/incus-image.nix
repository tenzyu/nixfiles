{nixpkgs, system, name, module, extraModules ? []}: let
  pkgs = nixpkgs.legacyPackages.${system};
  guest = nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      "${nixpkgs}/nixos/maintainers/scripts/incus/incus-virtual-machine-image.nix"
      ({lib, ...}: {
        networking.hostName = "neko7-${name}";
        system.stateVersion = "26.11";
        documentation.enable = lib.mkForce false;
        documentation.nixos.enable = lib.mkForce false;
        system.installer.channel.enable = false;
        users.users.root.initialHashedPassword = lib.mkForce "!";
        services.openssh.enable = lib.mkForce false;
        # Match the host Incus release line for the guest agent loader; the
        # daemon supplies the agent executable at boot. Avoid default LTS loader.
        virtualisation.incus.package = pkgs.incus;
        services.getty.helpLine = lib.mkForce "Manage this guest with the Incus agent.";
        services.tailscale = {enable = true; openFirewall = false;};
        networking.firewall.enable = true;
        environment.systemPackages = [pkgs.curl];
      })
      module
    ] ++ extraModules;
  };
  build = guest.config.system.build;
  # Both pinned nixpkgs releases use the native repart builder. Its
  # unshare --map-root-user requires a nested uid_map which a CI build
  # sandbox need not permit. Keep the original image builder and run it
  # inside Nixpkgs' KVM build environment, not outside the Nix sandbox.
  diskImage = pkgs.vmTools.runInLinuxVM (build.repartImage.overrideAttrs (_: {
    memSize = 8192;
  }));
in {
  "neko7-${name}-system" = guest.config.system.build.toplevel;
  "neko7-${name}-image" = pkgs.runCommand "${name}-incus-image" {nativeBuildInputs = [pkgs.qemu-utils];} ''
    mkdir -p "$out"
    test -s ${diskImage}/nixos.qcow2
    qemu-img check -f qcow2 ${diskImage}/nixos.qcow2
    ln -s ${diskImage}/nixos.qcow2 "$out/nixos.qcow2"
    set -- ${guest.config.system.build.metadata}/*/*.tar.xz
    test "$#" = 1
    test -s "$1"
    ln -s "$1" "$out/metadata.tar.xz"
  '';
}
