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
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  krb5,
  openssl,
  git,
  openssh,
  xdg-utils,
}:
withPackageTest "tty7" ./test.nix (stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "tty7";
  version = "26.10.0";
  src = fetchurl {
    url = "https://github.com/l0ng-ai/tty7/releases/download/v${finalAttrs.version}/tty7-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-IA9HuS0CYDjRM72IqONnH1oZEfLBCM88Kwg9KR8QKGE=";
  };
  nativeBuildInputs = [autoPatchelfHook makeWrapper copyDesktopItems];
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb krb5 openssl];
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
  desktopItems = [
    (makeDesktopItem {
      name = "tty7";
      desktopName = "tty7";
      comment = "Native terminal workspace";
      exec = "tty7-app";
      icon = "utilities-terminal";
      terminal = false;
      categories = ["System" "TerminalEmulator"];
    })
  ];
  installPhase = ''
    runHook preInstall
    install -Dm755 -t "$out/bin" tty7-app tty7
    cp -r completions "$out/bin/"
    install -Dm644 LICENSE "$out/share/licenses/tty7/LICENSE"
    wrapProgram "$out/bin/tty7-app" --suffix PATH : "${lib.makeBinPath [git openssh xdg-utils]}"
    runHook postInstall
  '';

  meta = {
    description = "Native terminal workspace";
    homepage = "https://github.com/l0ng-ai/tty7";
    license = lib.licenses.asl20;
    mainProgram = "tty7-app";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
}))
