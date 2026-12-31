{
  withPackageTest,
  lib,
  stdenvNoCC,
  stdenv,
  fetchurl,
  inputs,
  dpkg,
  xz,
  autoPatchelfHook,
  makeWrapper,
  wayland,
  libxkbcommon,
  libxcb,
  libx11,
  libxcursor,
  libxi,
  libxrandr,
  vulkan-loader,
  libGL,
  fontconfig,
  freetype,
  sqlite,
  libarchive,
  xdg-utils,
  fileChooser ? false,
  defaultFileManager ? false,
}:
withPackageTest "skwir" ./test.nix (stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "skwir";
  version = (builtins.fromTOML (builtins.readFile "${inputs.skwir}/Cargo.toml")).workspace.package.version;
  src = fetchurl {
    url = "https://github.com/skwir-org/skwir/releases/download/v${finalAttrs.version}/skwir-base_${finalAttrs.version}-1_amd64.deb";
    hash = "sha256-e8L98ORr4nRXufP6QY/hJg5ilvemz8mJ134r8KkGpbE=";
  };
  nativeBuildInputs = [dpkg xz autoPatchelfHook makeWrapper];
  sourceRoot = "root";
  buildInputs = [stdenv.cc.cc.lib libxkbcommon libxcb sqlite libarchive];
  runtimeDependencies = map lib.getLib [
    wayland
    libxkbcommon
    libxcb
    libx11
    libxcursor
    libxi
    libxrandr
    vulkan-loader
    libGL
    fontconfig
    freetype
  ];
  strictDeps = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 usr/bin/skwir "$out/bin/skwir"
    ln -s skwir "$out/bin/skw"
    install -Dm755 usr/lib/skwir/skwir-archive-worker "$out/lib/skwir/skwir-archive-worker"
    mkdir -p "$out/share"
    cp -r usr/share/skwir usr/share/icons "$out/share/"
    install -Dm644 -t "$out/share/applications" usr/share/applications/org.skwir.skwir.desktop
    ${lib.optionalString (!defaultFileManager) ''
      sed -i '/^MimeType=/d' "$out/share/applications/org.skwir.skwir.desktop"
    ''}
    ${lib.optionalString defaultFileManager ''
      install -Dm644 -t "$out/share/applications" usr/share/applications/org.skwir.skwir.view.desktop
    ''}
    ${lib.optionalString fileChooser ''
      cp -r usr/share/dbus-1 usr/share/xdg-desktop-portal "$out/share/"
      substituteInPlace "$out/share/dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service" \
        --replace-fail /usr/bin/skwir "$out/bin/skwir"
    ''}
    wrapProgram "$out/bin/skwir" --prefix PATH : "${lib.makeBinPath [xdg-utils]}"
    runHook postInstall
  '';
  meta = {
    description = "Native file manager (upstream base release)";
    homepage = "https://github.com/skwir-org/skwir";
    license = lib.licenses.asl20;
    mainProgram = "skwir";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
}))
