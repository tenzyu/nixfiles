{
  pkgs,
  upstream,
  fileChooser ? false,
  defaultFileManager ? false,
}:
pkgs.symlinkJoin {
  name = "skwir-${upstream.version}";
  inherit (upstream) pname version meta;
  paths = [upstream];
  passthru = {inherit upstream;};
  postBuild =
    pkgs.lib.optionalString (!fileChooser) ''
      rm -r "$out/share/xdg-desktop-portal" "$out/share/dbus-1"
    ''
    + pkgs.lib.optionalString (!defaultFileManager) ''
      rm "$out/share/applications/org.skwir.skwir.desktop"
      sed '/^MimeType=/d' "${upstream}/share/applications/org.skwir.skwir.desktop" > "$out/share/applications/org.skwir.skwir.desktop"
      rm "$out/share/applications/org.skwir.skwir.view.desktop"
    '';
}
