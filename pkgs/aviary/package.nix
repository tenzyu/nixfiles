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
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "aviary";
  version = "0.3.0";
  src = fetchurl {
    url = "https://github.com/Catvert/aviary/releases/download/v${finalAttrs.version}/aviary-${finalAttrs.version}-x86_64-linux.tar.gz";
    hash = "sha256-R36EaB4XANBhn7r0IbtT1hUvRFV31s24i+9Nhr9H3rc=";
  };
  nativeBuildInputs = [autoPatchelfHook];
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb fontconfig];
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

  installPhase = ''
    runHook preInstall
    install -Dm755 aviary "$out/bin/aviary"
    install -Dm644 aviary.desktop "$out/share/applications/aviary.desktop"
    sed -i '/^MimeType=/d' "$out/share/applications/aviary.desktop"
    install -Dm644 aviary.svg "$out/share/icons/hicolor/scalable/apps/aviary.svg"
    install -Dm644 LICENSE "$out/share/licenses/aviary/LICENSE"
    install -Dm644 NOTICE "$out/share/licenses/aviary/NOTICE"
    runHook postInstall
  '';

  meta = {
    description = "Desktop email, calendar and kanban client";
    homepage = "https://github.com/Catvert/aviary";
    license = lib.licenses.asl20;
    mainProgram = "aviary";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
