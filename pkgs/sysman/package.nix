{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  nix-update-script,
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
stdenv.mkDerivation (finalAttrs: {
  pname = "sysman";
  version = "0.3.0";
  src = fetchurl {
    url = "https://github.com/mah3uz/sysman/releases/download/v${finalAttrs.version}/sysman-${finalAttrs.version}-x86_64.tar.gz";
    hash = "sha256-fhrDBMQ6ryy/bys4D+/LgDRG3210RiYDrF2mNGj2VNg=";
  };
  nativeBuildInputs = [autoPatchelfHook];
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb];
  # GPUI resolves display/graphics libraries via dlopen. Keep search paths
  # in the executable, not LD_LIBRARY_PATH inherited by launched programs.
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
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 usr/bin/sysman "$out/bin/sysman"
    install -Dm755 usr/bin/sysmand "$out/bin/sysmand"
    mkdir -p "$out/share"
    cp -r usr/share/icons "$out/share/"
    install -Dm644 usr/share/applications/sysman.desktop "$out/share/applications/sysman.desktop"
    sed -i '/^MimeType=/d' "$out/share/applications/sysman.desktop"
    # Never install upstream privileged helpers, services or autostart files.
    runHook postInstall
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = ["--flake" "sysman"];
  };
  meta = {
    description = "Linux system monitor and opt-in collector";
    homepage = "https://github.com/mah3uz/sysman";
    license = lib.licenses.mit;
    mainProgram = "sysman";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
