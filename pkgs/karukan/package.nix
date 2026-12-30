{
  withPackageTest,
  rustPlatform,
  fetchFromGitHub,
  cmake,
  pkg-config,
  kdePackages,
  fcitx5,
  libxkbcommon,
  aws-lc,
  oniguruma,
}:
withPackageTest "karukan" ./test.nix (rustPlatform.buildRustPackage {
  pname = "fcitx5-karukan";
  version = "0.1.0-unstable-2026-12-06";

  src = fetchFromGitHub {
    owner = "togatoga";
    repo = "karukan";
    rev = "9e98d966d2481d2aefe9910416ce78778462fca6";
    hash = "sha256-fZHr2hObJ2me73jcXFvBYaJLE4Kbu7wmahFBJMvs2Fg=";
  };
  cargoHash = "sha256-Wz/RO6wm9mjcyjPaUrFFXFj2DVqa1+D0qU04ih1xAMo=";

  nativeBuildInputs = [
    cmake
    pkg-config
    rustPlatform.bindgenHook
  ];
  buildInputs = [kdePackages.extra-cmake-modules fcitx5 libxkbcommon aws-lc oniguruma];

  dontUseCmakeConfigure = true;
  buildPhase = ''
    runHook preBuild
    cmake -S karukan-im/fcitx5/fcitx5-addon -B build \
      -DCMAKE_INSTALL_PREFIX="$out" -DCMAKE_BUILD_TYPE=Release \
      -DKARUKAN_NATIVE=OFF
    cmake --build build
    runHook postBuild
  '';
  doCheck = false;
  doInstallCheck = true;
  installCheckPhase = ''
    test -s "$out/share/fcitx5/addon/karukan.conf"
    test -s "$out/share/fcitx5/inputmethod/karukan.conf"
    ldd -r "$out/lib/fcitx5/karukan.so" > linkage
    grep -F "libkarukan_fcitx5.so => $out/" linkage
    if grep -E "not found|undefined symbol" linkage; then exit 1; fi
  '';
  installPhase = ''
    runHook preInstall
    cmake --install build
    runHook postInstall
  '';
})
