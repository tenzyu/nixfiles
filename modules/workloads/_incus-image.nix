{
  nixpkgs,
  host,
  system,
  name,
  module,
}: let
  pkgs = nixpkgs.legacyPackages.${system};
  guest = nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      {nixpkgs.pkgs = pkgs;}
      "${nixpkgs}/nixos/maintainers/scripts/incus/incus-virtual-machine-image.nix"
      ({lib, ...}: {
        networking.hostName = "${host}-${name}";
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
        services.tailscale = {
          enable = true;
          openFirewall = false;
        };
        networking.firewall.enable = true;
        environment.systemPackages = [pkgs.curl];
      })
      module
    ];
  };
  build = guest.config.system.build;
  # Both pinned nixpkgs releases use the native repart builder. Its
  # unshare --map-root-user requires a nested uid_map which a CI build
  # sandbox need not permit. Keep the original image builder and run it
  # inside Nixpkgs' KVM build environment, not outside the Nix sandbox.
  # The vmTools initrd ships xz and zstd but lacks libz for kmod.
  vmTools = pkgs.vmTools.override {
    kmod = pkgs.kmod.overrideAttrs (old: {
      mesonFlags = old.mesonFlags ++ ["-Dzlib=disabled"];
    });
  };
  diskImage = vmTools.runInLinuxVM (build.repartImage.overrideAttrs (old: {
    memSize = 8192;
    # vmTools starts with a tmpfs root and a separate tmpfs /tmp by default.
    # Repart makes a temporary filesystem before writing the final image.
    # Give it sparse, disk-backed workspace in the guest, not guest RAM.
    # The 128 GiB logical capacity does not preallocate host disk blocks.
    mountDisk = "1";
    preVM =
      (old.preVM or "")
      + ''
        diskImage="$PWD/repart-scratch.raw"
        ${pkgs.coreutils}/bin/truncate -s 128G "$diskImage"
        ${pkgs.e2fsprogs}/bin/mkfs.ext4 -q -F -i 65536 -m 0 \
          -E lazy_itable_init=1,lazy_journal_init=1 "$diskImage"
      '';
    prePatch =
      ''
        mkdir -p /build
        cd /build
        export NIX_BUILD_TOP=/build TMPDIR=/build TMP=/build TEMP=/build TEMPDIR=/build
        export SYSTEMD_LOG_TARGET=console-prefixed SYSTEMD_LOG_LEVEL=info
        df -h /build /tmp
        test "$(stat -f -c %T /build)" = ext2/ext3
      ''
      + (old.prePatch or "");
  }));
in {
  system = build.toplevel;
  image = pkgs.runCommand "${name}-incus-image" {nativeBuildInputs = [pkgs.qemu-utils];} ''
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
