{
  flake.modules.user.herdr = {
    config,
    lib,
    helpers,
    pkgs,
    ...
  }: let
    stock = pkgs.llm-agents.herdr;
    # Herdr 0.9.5 has no OSC 52 preference setting (upstream #6035).
    clipboardFallback = pkgs.writeShellScriptBin "wl-copy" (lib.replaceStrings
      ["@HERDR@" "@HERDR_DIR@" "@WL_COPY@" "@READLINK@"]
      ["${stock}/bin/herdr" "${stock}/bin" "${pkgs.wl-clipboard}/bin/wl-copy" "${pkgs.coreutils}/bin/readlink"]
      (builtins.readFile ./herdr-wl-copy.sh));
    jayHerdr = pkgs.symlinkJoin {
      name = "${stock.name}-jay";
      inherit (stock) pname version meta;
      paths = [stock];
      nativeBuildInputs = [pkgs.makeWrapper];
      postBuild = ''
        wrapProgram "$out/bin/herdr" --prefix PATH : ${clipboardFallback}/bin
      '';
      passthru.unwrapped = stock;
    };
  in {
    config = lib.mkIf (config.local.features.herdr.enable && helpers.featureEnabled "jay" config.local.features) {
      local.herdr.package = jayHerdr;
    };
  };
}
