{
  inputs,
  self,
  ...
}: {
  flake.modules.nixos.hyprland-core = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.hyprland-core.enable {
      programs.hyprland = {
        enable = true;
        withUWSM = true;
      };
    };
  };

  flake.modules.user.hyprland-core = {
    config,
    helpers,
    lib,
    osConfig,
    pkgs,
    ...
  }: let
    cfg = config.local.hyprland;
    inherit (config.local) features;
    toLua = lib.generators.toLua {};
    renderArgs = value:
      if builtins.isAttrs value && value ? _args
      then lib.concatMapStringsSep ", " toLua value._args
      else toLua value;
    isLocal = value: builtins.isAttrs value && value ? _var;
    locals = lib.filterAttrs (_: isLocal) cfg.settings;
    calls = lib.filterAttrs (_: value: !isLocal value) cfg.settings;
    early = lib.unique (lib.concatMap (prefix: lib.filter (lib.hasPrefix prefix) (lib.attrNames calls)) ["$" "bezier" "curve" "name" "output"]);
    callOrder = early ++ lib.subtractLists early (lib.attrNames calls);
    luaConfig = lib.concatStrings [
      (lib.optionalString themed ''
        local configHome = os.getenv("XDG_CONFIG_HOME") or ${toLua config.xdg.configHome}
        package.path = configHome .. "/hypr/?.lua;" .. package.path
        local colors = require("themes.catppuccin")
      '')
      (lib.concatMapAttrsStringSep "" (name: value: "local ${value.name or name} = ${renderArgs value._var}\n") locals)
      (lib.concatMapStrings (name:
          lib.concatMapStrings (value: "hl.${name}(${renderArgs value})\n") (lib.toList calls.${name}))
        callOrder)
      (lib.optionalString cfg.manageSession ''
        hl.on("hyprland.start", function()
          hl.exec_cmd("${pkgs.dbus}/bin/dbus-update-activation-environment --systemd DISPLAY HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE && systemctl --user stop hyprland-session.target && systemctl --user start hyprland-session.target")
        end)
        hl.on("hyprland.shutdown", function()
          os.execute("systemctl --user stop hyprland-session.target && sleep 0.1")
        end)
      '')
    ];
    hyprland = inputs.wrappers.wrappers.hyprland.apply {
      inherit pkgs;
      configFile = luaConfig;
    };
    package = cfg.package.override {enableXWayland = cfg.xwayland;};
    portal =
      if cfg.package != null && cfg.portalPackage != null && (lib.functionArgs cfg.portalPackage.override) ? hyprland
      then cfg.portalPackage.override {hyprland = package;}
      else cfg.portalPackage;
    catppuccin = config.local.catppuccin;
    theme = catppuccin.hyprland or {};
    themed = helpers.featureEnabled "catppuccin" features && (catppuccin.enable or false) && (theme.enable or (catppuccin.autoEnable or catppuccin.enable or false));
    flavor = theme.flavor or (catppuccin.flavor or "mocha");
    accent = theme.accent or (catppuccin.accent or "mauve");
    sources = self.lib.catppuccinSources pkgs;
    themeFile = pkgs.runCommandLocal "catppuccin-hyprland-${flavor}-${accent}.lua" {} ''
      install -m644 ${sources.hyprland}/catppuccin-${flavor}.lua "$out"
      sed -i 's|^return M$|M.accent = M.${accent}\nM.accentAlpha = M.${accent}Alpha\n\n&|' "$out"
    '';
  in {
    options.local.hyprland = {
      package = lib.mkPackageOption pkgs "hyprland" {nullable = true;};
      portalPackage = lib.mkPackageOption pkgs "xdg-desktop-portal-hyprland" {nullable = true;};
      xwayland = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
      manageSession = lib.mkOption {
        type = lib.types.bool;
        default = !(osConfig.programs.hyprland.withUWSM or false);
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf inputs.wrappers.lib.types.hyprConfValue;
        default = {};
      };
    };

    config = lib.mkIf features.hyprland-core.enable {
      home.packages =
        lib.optionals (cfg.package != null) ([package] ++ lib.optional cfg.xwayland pkgs.xwayland)
        ++ lib.optionals (portal != null) [pkgs.xdg-desktop-portal portal];
      home.sessionVariables.NIX_XDG_DESKTOP_PORTAL_DIR = lib.mkIf (portal != null) "${portal}/share/xdg-desktop-portal/portals";
      systemd.user.sessionVariables.NIX_XDG_DESKTOP_PORTAL_DIR = lib.mkIf (portal != null) "${portal}/share/xdg-desktop-portal/portals";
      xdg.configFile = {
        "hypr/hyprland.lua" = lib.mkIf (luaConfig != "") {
          text = hyprland.constructFiles.userConfig.content;
        };
        "hypr/.luarc.json" = lib.mkIf (cfg.package != null) {
          text = builtins.toJSON {
            workspace.library = ["${package}/share/hypr/stubs"];
            diagnostics.globals = ["hl"];
          };
        };
        "hypr/themes/catppuccin.lua" = lib.mkIf themed {source = themeFile;};
        "systemd/user/hyprland-session.target" = lib.mkIf cfg.manageSession {
          text = ''
            [Unit]
            Description=Hyprland compositor session
            Documentation=man:systemd.special(7)
            BindsTo=graphical-session.target
            Wants=graphical-session-pre.target
            After=graphical-session-pre.target
            PropagatesStopTo=graphical-session.target
          '';
        };
      };
    };
  };
}
