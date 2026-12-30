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
withPackageTest "sysman" ./test.nix (stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "sysman";
  version = "0.3.0";
  src = fetchurl {
    url = "https://github.com/mah3uz/sysman/releases/download/v${finalAttrs.version}/sysman-${finalAttrs.version}-x86_64.tar.gz";
    hash = "sha256-fhrDBMQ6ryy/bys4D+/LgDRG3210RiYDrF2mNGj2VNg=";
  };
  nativeBuildInputs = [autoPatchelfHook];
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

  installPhase = ''
    runHook preInstall
    install -Dm755 -t "$out/bin" usr/bin/sysman usr/bin/sysmand
    mkdir -p "$out/share"
    cp -r usr/share/icons "$out/share/"
    install -Dm644 -t "$out/share/applications" usr/share/applications/sysman.desktop
    sed -i '/^MimeType=/d' "$out/share/applications/sysman.desktop"
    # Never install upstream privileged helpers, services or autostart files.
    runHook postInstall
  '';

  meta = {
    description = "Linux system monitor and opt-in collector";
    homepage = "https://github.com/mah3uz/sysman";
    license = lib.licenses.mit;
    mainProgram = "sysman";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
}))
