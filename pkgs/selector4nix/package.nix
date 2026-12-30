{
  withPackageTest,
  lib,
  stdenvNoCC,
  fetchurl,
  inputs,
}:
withPackageTest "selector4nix" ./test.nix (stdenvNoCC.mkDerivation rec {
  pname = "selector4nix";
  version = (builtins.fromTOML (builtins.readFile "${inputs.selector4nix}/Cargo.toml")).workspace.package.version;
  # Upstream's release tarball contains a statically linked musl executable.
  # The tagged source build is not present in the upstream Cachix cache.
  src = fetchurl {
    url = "https://github.com/StarryReverie/selector4nix/releases/download/v${version}/selector4nix-x86_64-unknown-linux-musl.tar.gz";
    sha256 = "93a18b42cb6704fa0d2b67150517250798538f518e080273fb6373fbc7903a0e";
  };
  sourceRoot = ".";
  dontBuild = true;
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 selector4nix "$out/bin/selector4nix"
    install -Dm644 LICENSE "$out/share/licenses/selector4nix/LICENSE"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test "$("$out/bin/selector4nix" --version)" = "selector4nix ${version}"
    runHook postInstallCheck
  '';
  meta = {
    description = "Latency-aware Nix substituter selection proxy";
    homepage = "https://github.com/StarryReverie/selector4nix";
    license = lib.licenses.gpl3Plus;
    mainProgram = "selector4nix";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
