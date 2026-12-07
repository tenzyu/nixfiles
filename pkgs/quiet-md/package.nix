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
  zstd,
  makeWrapper,
  xdg-utils,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "quiet-md";
  version = "0.2.3";
  src = fetchurl {
    url = "https://github.com/s1dashu/quiet-md/releases/download/v${finalAttrs.version}/quiet-md-bin-${finalAttrs.version}-1-x86_64.pkg.tar.zst";
    hash = "sha256-uOm1Kd/xAVuhuPA6lr2JG4QOEE9ZOq7AmvZHW6q7c3M=";
  };
  nativeBuildInputs = [autoPatchelfHook zstd makeWrapper];
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb fontconfig];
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
  sourceRoot = ".";
  installPhase = ''
    runHook preInstall
    install -Dm755 usr/bin/quiet_md "$out/bin/quiet_md"
    install -Dm755 usr/bin/quiet "$out/bin/quiet"
    mkdir -p "$out/share"
    cp -r usr/share/icons usr/share/licenses "$out/share/"
    install -Dm644 usr/share/applications/com.s1dashu.quietmd.desktop "$out/share/applications/com.s1dashu.quietmd.desktop"
    sed -i '/^MimeType=/d' "$out/share/applications/com.s1dashu.quietmd.desktop"
    wrapProgram "$out/bin/quiet_md" --prefix PATH : "${lib.makeBinPath [xdg-utils]}"
    runHook postInstall
  '';

  passthru.updateScript = nix-update-script {
    extraArgs = ["--flake" "quiet-md"];
  };
  meta = {
    description = "Local-first Markdown notebook";
    homepage = "https://github.com/s1dashu/quiet-md";
    license = lib.licenses.mit;
    mainProgram = "quiet_md";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
