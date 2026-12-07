{
  symlinkJoin,
  aviaryUpstream,
}:
symlinkJoin {
  name = "aviary-${aviaryUpstream.version}";
  inherit (aviaryUpstream) pname version meta;
  paths = [aviaryUpstream];

  # Keep the signed upstream derivation unchanged.
  postBuild = ''
    rm "$out/share/applications/aviary.desktop"
    sed '/^MimeType=/d' "${aviaryUpstream}/share/applications/aviary.desktop" > "$out/share/applications/aviary.desktop"
  '';
  passthru.upstream = aviaryUpstream;
}
