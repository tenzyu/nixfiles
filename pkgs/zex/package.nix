{
  lib,
  stdenvNoCC,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  wayland,
  libxkbcommon,
  vulkan-loader,
  libGL,
  fontconfig,
  freetype,
  libx11,
  libxcursor,
  libxi,
  libxrandr,
  libxcb,
  appimageTools,
  makeWrapper,
  xdg-utils,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "zex";
  version = "1.4.0";
  src = fetchurl {
    url = "https://github.com/ejalxndr/zex/releases/download/v${finalAttrs.version}/zex-${finalAttrs.version}-linux-x86_64.AppImage";
    hash = "sha256-jI/4Js2Tel9klzgVRPJteWAWBP3Z+GYP9egf1MI/V9c=";
  };
  nativeBuildInputs = [autoPatchelfHook makeWrapper];
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb];
  # Libraries loaded with dlopen, not listed in DT_NEEDED.
  runtimeDependencies = map lib.getLib [
    wayland
    libxkbcommon
    vulkan-loader
    libGL
    fontconfig
    freetype
    libx11
    libxcursor
    libxi
    libxrandr
    libxcb
  ];
  strictDeps = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    # Unpack without executing the AppImage runtime or bundled drivers.
    root="${appimageTools.extract {inherit (finalAttrs) pname version src;}}"
    install -Dm755 "$root/usr/bin/zex" "$out/bin/zex"
    mkdir -p "$out/share"
    cp -r "$root/usr/share/icons" "$out/share/"
    install -Dm644 "$root/usr/share/applications/zex.desktop" "$out/share/applications/zex.desktop"
    sed -i '/^MimeType=/d' "$out/share/applications/zex.desktop"
    wrapProgram "$out/bin/zex" --prefix PATH : "${lib.makeBinPath [xdg-utils]}"
    runHook postInstall
  '';

  meta = {
    description = "Native file manager";
    homepage = "https://github.com/ejalxndr/zex";
    license = lib.licenses.asl20;
    mainProgram = "zex";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
