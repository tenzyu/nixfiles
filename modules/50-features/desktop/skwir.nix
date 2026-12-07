{inputs, ...}: {
  flake.modules.homeManager.skwir = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.programs.skwir;
    upstream = inputs.skwir.packages.${pkgs.stdenv.hostPlatform.system}.minimal;
    # The upstream package includes portal activation files even when its
    # HM fileChooser option is off. Keep the trial's existing portal and
    # MIME policy; retain upstream integration only on explicit opt-in.
    package = upstream.overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + lib.optionalString (!cfg.fileChooser.enable) ''
          rm -r "$out/share/xdg-desktop-portal" "$out/share/dbus-1"
        ''
        + lib.optionalString (!cfg.defaultFileManager) ''
          sed -i '/^MimeType=/d' "$out/share/applications/org.skwir.skwir.desktop"
          rm "$out/share/applications/org.skwir.skwir.view.desktop"
        '';
    });
  in {
    imports = [inputs.skwir.homeManagerModules.default];
    config = lib.mkIf config.local.features.skwir.enable {
      programs.skwir = {
        enable = true;
        package = lib.mkDefault package;
        fileChooser.enable = lib.mkDefault false;
        defaultFileManager = lib.mkDefault false;
        checkSettings = lib.mkDefault true;
      };
    };
  };
}
