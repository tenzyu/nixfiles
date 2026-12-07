# Native repackaging of pinned, published Linux binaries for the trial.
# No upstream installer, FHS environment, bundled driver, portal or service.
{pkgs}: let
  inherit (pkgs) lib;
  gpuLibs = with pkgs; [
    stdenv.cc.cc.lib
    libxkbcommon
    libxcb
    libx11
    libxcursor
    libxi
    libxrandr
    wayland
    vulkan-loader
    libGL
    fontconfig
    freetype
  ];
  mkApp = {
    pname,
    version,
    repo,
    artifact,
    hash,
    license,
    mainProgram ? pname,
    gui ? mainProgram,
    inputs ? [],
    tools ? [],
    runtime ? [],
    unpack ? "",
    install,
  }: pkgs.stdenv.mkDerivation {
    inherit pname version;
    src = pkgs.fetchurl {
      url = "https://github.com/${repo}/releases/download/v${version}/${artifact}";
      sha256 = hash;
    };
    nativeBuildInputs = [pkgs.autoPatchelfHook pkgs.makeWrapper] ++ tools;
    buildInputs = gpuLibs ++ inputs;
    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin" "$out/share/applications"
      ${unpack}
      ${install}
      # Do not add default-handler candidates during evaluation, even when
      # no explicit default exists for a MIME type. Launch from Rofi instead.
      sed -i '/^MimeType=/d' "$out/share/applications/"*.desktop
      wrapProgram "$out/bin/${gui}" \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath (gpuLibs ++ inputs)} \
        ${lib.optionalString (runtime != []) "--prefix PATH : ${lib.makeBinPath runtime}"}
      runHook postInstall
    '';
    meta = {
      homepage = "https://github.com/${repo}";
      description = "Native trial package for ${pname}";
      inherit license mainProgram;
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  };
  zexVersion = "1.4.0";
  zexArtifact = "zex-${zexVersion}-linux-x86_64.AppImage";
  zexHash = "8c8ff826cd937a5f6497381544f26d79601604fdd9f8660ff5e81fd4c23f57d7";
  zexExtracted = pkgs.appimageTools.extract {
    pname = "zex";
    version = zexVersion;
    src = pkgs.fetchurl {
      url = "https://github.com/ejalxndr/zex/releases/download/v${zexVersion}/${zexArtifact}";
      sha256 = zexHash;
    };
  };
  unpackTar = ''
    tar xf "$src" --strip-components=1
  '';
  copyIcons = ''
    cp -r usr/share/icons "$out/share/"
  '';
in {
  skwir = mkApp {
    pname = "skwir";
    version = "0.9.1";
    repo = "skwir-org/skwir";
    artifact = "skwir-minimal_0.9.1-1_amd64.deb";
    hash = "7c2251b8999b9d37521e3be4ca81b0d60f9a70c7121aa18ebb4ccdac0f964738";
    license = lib.licenses.asl20;
    inputs = [pkgs.libarchive pkgs.sqlite];
    tools = [pkgs.dpkg pkgs.xz];
    runtime = [pkgs.xdg-utils];
    unpack = ''
      dpkg-deb -x "$src" .
    '';
    install = ''
      install -Dm755 usr/bin/skwir "$out/bin/skwir"
      ln -s skwir "$out/bin/skw"
      install -Dm755 usr/lib/skwir/skwir-archive-worker "$out/lib/skwir/skwir-archive-worker"
      cp -r usr/share/skwir "$out/share/"
      ${copyIcons}
      install -Dm644 usr/share/applications/org.skwir.skwir.desktop "$out/share/applications/org.skwir.skwir.desktop"
      # Never expose the optional D-Bus FileChooser portal or generic viewer.
    '';
  };
  zex = mkApp {
    pname = "zex";
    version = zexVersion;
    repo = "ejalxndr/zex";
    artifact = zexArtifact;
    hash = zexHash;
    license = lib.licenses.asl20;
    runtime = [pkgs.xdg-utils];
    install = ''
      # Use the host's Nix libraries, not AppRun or the bundled ELF libraries.
      install -Dm755 ${zexExtracted}/usr/bin/zex "$out/bin/zex"
      cp -r ${zexExtracted}/usr/share/icons "$out/share/"
      install -Dm644 ${zexExtracted}/usr/share/applications/zex.desktop "$out/share/applications/zex.desktop"
    '';
  };
  tty7 = mkApp {
    pname = "tty7";
    version = "26.10.0";
    repo = "l0ng-ai/tty7";
    artifact = "tty7-26.10.0-linux-x86_64.tar.gz";
    hash = "200f47b92d026038d133bd88a8e3671f5a1911f2c108cf3c2b083d291f102861";
    license = lib.licenses.asl20;
    mainProgram = "tty7-app";
    inputs = [pkgs.krb5 pkgs.openssl];
    runtime = [pkgs.git pkgs.openssh pkgs.xdg-utils];
    unpack = unpackTar;
    install = ''
      install -Dm755 tty7-app "$out/bin/tty7-app"
      install -Dm755 tty7 "$out/bin/tty7"
      cp -r completions "$out/bin/"
      install -Dm644 LICENSE "$out/share/licenses/tty7/LICENSE"
      cat > "$out/share/applications/tty7.desktop" <<'DESKTOP'
      [Desktop Entry]
      Type=Application
      Name=tty7
      Comment=Native terminal workspace
      Exec=tty7-app
      Icon=utilities-terminal
      Terminal=false
      Categories=System;TerminalEmulator;
      DESKTOP
    '';
  };
  quiet-md = mkApp {
    pname = "quiet-md";
    version = "0.2.3";
    repo = "s1dashu/quiet-md";
    artifact = "quiet-md-bin-0.2.3-1-x86_64.pkg.tar.zst";
    hash = "b8e9b529dff1015ba1b8f03a96bd891b840e104f593aaec09af6475baabb7373";
    license = lib.licenses.mit;
    mainProgram = "quiet_md";
    tools = [pkgs.zstd];
    runtime = [pkgs.xdg-utils];
    unpack = ''
      tar --use-compress-program=unzstd -xf "$src"
    '';
    install = ''
      install -Dm755 usr/bin/quiet_md "$out/bin/quiet_md"
      install -Dm755 usr/bin/quiet "$out/bin/quiet"
      ${copyIcons}
      cp -r usr/share/licenses "$out/share/"
      install -Dm644 usr/share/applications/com.s1dashu.quietmd.desktop "$out/share/applications/com.s1dashu.quietmd.desktop"
    '';
  };
  aviary = mkApp {
    pname = "aviary";
    version = "0.3.0";
    repo = "Catvert/aviary";
    artifact = "aviary-0.3.0-x86_64-linux.tar.gz";
    hash = "477e84681e1700d0619fbaf421bb53d6152f445577d6cdb88bef4d86bf47deb7";
    license = lib.licenses.asl20;
    inputs = [pkgs.dbus pkgs.openssl];
    runtime = [pkgs.xdg-utils];
    unpack = unpackTar;
    install = ''
      install -Dm755 aviary "$out/bin/aviary"
      install -Dm644 aviary.desktop "$out/share/applications/aviary.desktop"
      install -Dm644 aviary.svg "$out/share/icons/hicolor/scalable/apps/aviary.svg"
      install -Dm644 LICENSE "$out/share/licenses/aviary/LICENSE"
      install -Dm644 NOTICE "$out/share/licenses/aviary/NOTICE"
    '';
  };
  sysman = mkApp {
    pname = "sysman";
    version = "0.3.0";
    repo = "mah3uz/sysman";
    artifact = "sysman-0.3.0-x86_64.tar.gz";
    hash = "7e1ac304c43aaf2cbf6f2b380fefcb803446df6d74462603ac5da63468f654d8";
    license = lib.licenses.mit;
    unpack = unpackTar;
    install = ''
      install -Dm755 usr/bin/sysman "$out/bin/sysman"
      install -Dm755 usr/bin/sysmand "$out/bin/sysmand"
      ${copyIcons}
      install -Dm644 usr/share/applications/sysman.desktop "$out/share/applications/sysman.desktop"
      # Deliberately exclude sysman-helper and upstream system/user units.
    '';
  };
}
