{
  withPackageTest,
  lib,
  stdenv,
  fetchFromGitHub,
  meson,
  ninja,
  pkg-config,
  git,
  wayland,
  wayland-scanner,
  wayland-protocols,
  sqlite,
  xxhash,
}:
withPackageTest "cclip" ./test.nix (stdenv.mkDerivation (finalAttrs: {
  pname = "cclip";
  version = "3.3.1";

  src = fetchFromGitHub {
    owner = "heather7283";
    repo = "cclip";
    tag = finalAttrs.version;
    hash = "sha256-rjDCYag0aG9mZuwzWNS5z/CzeEtpdjc9iMypKqIZK60=";
  };

  # Remove when cclipd drains the queue at shutdown without locking during writes. Verify burst/stop and package-cclip without this patch.
  patches = [./db-queue.patch];

  # Direct ext-data-control-v1 client bindings. PRIMARY is supported at v1
  # (the legacy wlroots interface required v2). Use official protocol XML.
  # No additional runtime adapter, daemon, or dual-protocol negotiation.
  postPatch = ''
    cp ${wayland-protocols}/share/wayland-protocols/staging/ext-data-control/ext-data-control-v1.xml protocol/
    substituteInPlace protocol/meson.build \
      --replace-fail wlr-data-control-unstable-v1 ext-data-control-v1
    substituteInPlace src/cclipd/wayland.c src/cclip/actions/copy.c \
      --replace-fail wlr-data-control-unstable-v1 ext-data-control-v1 \
      --replace-fail zwlr_data_control_ ext_data_control_ \
      --replace-fail '&ext_data_control_manager_v1_interface, 2' '&ext_data_control_manager_v1_interface, 1'
    substituteInPlace src/cclipd/wayland.c --replace-fail wlr_data_control_offer ext_data_control_offer
    substituteInPlace src/cclip/actions/copy.c --replace-fail wlr-data-control-manager ext-data-control-manager
  '';

  nativeBuildInputs = [meson ninja pkg-config git wayland-scanner];
  buildInputs = [wayland sqlite xxhash];

  meta = {
    description = "Event-driven ext-data-control-v1 Wayland clipboard history manager";
    homepage = "https://github.com/heather7283/cclip";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
    mainProgram = "cclip";
  };
}))
