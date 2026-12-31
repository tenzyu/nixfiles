{
  withPackageTest,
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
withPackageTest "aviary" ./test.nix (stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "aviary";
  version = "0.3.3";
  src = fetchurl {
    url = "https://github.com/Catvert/aviary/releases/download/v${finalAttrs.version}/aviary-${finalAttrs.version}-x86_64-linux.tar.gz";
    hash = "sha256-Qlu5Mm1r/EmNa1AEmbONRwlNjWc0j71UeB50/QHBcvc=";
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
    install -Dm644 -t "$out/share/licenses/aviary" LICENSE NOTICE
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
}))
