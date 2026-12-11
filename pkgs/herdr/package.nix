{
  lib,
  stdenvNoCC,
  fetchurl,
  fetchFromGitHub,
  installShellFiles,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "herdr";
  version = "0.9.5";

  src = fetchurl {
    url = "https://github.com/herdrdev/herdr/releases/download/v${finalAttrs.version}/herdr-linux-x86_64";
    hash = "sha256-FNnovItKngEY13wyJm921GHwm0A0LrI3UpYL2J9Zkp0=";
  };

  integrationSource = fetchFromGitHub {
    owner = "herdrdev";
    repo = "herdr";
    tag = "v${finalAttrs.version}";
    hash = "sha256-N7e7oCKxeCoxek6UT8Lweq16rSsQQi34QMb7C2iNpm8=";
  };

  nativeBuildInputs = [installShellFiles];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 "$src" "$out/bin/herdr"
    installShellCompletion --cmd herdr \
      --bash <("$out/bin/herdr" completion bash) \
      --fish <("$out/bin/herdr" completion fish) \
      --zsh <("$out/bin/herdr" completion zsh)

    install -d "$out/share/herdr" "$out/share/skills/herdr"
    cp -r "$integrationSource/src/integration/assets" "$out/share/herdr/integrations"
    chmod -R u+w "$out/share/herdr/integrations"
    find "$out/share/herdr/integrations" -name '*.test.ts' -delete
    cp -r "$integrationSource/skills/herdr" "$out/share/skills/herdr/"
    install -Dm644 "$integrationSource/LICENSE" "$out/share/licenses/herdr/LICENSE"

    runHook postInstall
  '';

  meta = {
    description = "Terminal workspace manager for AI coding agents";
    homepage = "https://herdr.dev";
    license = lib.licenses.asl20;
    mainProgram = "herdr";
    platforms = ["x86_64-linux"];
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
  };
})
