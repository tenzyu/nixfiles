{
  buildGoModule,
  fetchFromGitHub,
  lib,
}:
buildGoModule {
  pname = "agenttransfer";
  version = "unstable-5c30adb";
  src = fetchFromGitHub {
    owner = "shehryarsaroya";
    repo = "agenttransfer";
    rev = "5c30adb67641ab9eca8a43281f72864192f98b5c";
    hash = "sha256-L+HLY3SLjRJ95p0a9ZPlKjinO/1jWNr43ziDUCZcyOc=";
  };
  vendorHash = "sha256-+oA22b0qkqHzEvCgyehWtNO1SAdVFJoVEFM2CiYjsCU=";
  env.CGO_ENABLED = "0";
  patches = [../../patches/agenttransfer/private-drive.patch];
  postPatch = ''
    cp ${../../patches/agenttransfer}/*.go internal/server/
  '';
  postInstall = ''
    install -Dm644 LICENSE "$out/share/licenses/agenttransfer/LICENSE"
  '';
  meta = {
    license = lib.licenses.mit;
    mainProgram = "agenttransfer";
    platforms = lib.platforms.linux;
  };
  subPackages = ["."];
  checkPhase = "go test -count=1 ./internal/server -run '^TestDrive'";
}
