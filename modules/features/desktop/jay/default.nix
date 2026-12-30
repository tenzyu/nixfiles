{self, ...}: {
  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    packages = lib.optionalAttrs (lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.swaylock) {inherit (pkgs) swaylock;};
  };

  flake.modules.nixos.jay = {
    config,
    lib,
    pkgs,
    ...
  }: let
    jay = config.local.jay.package;
    startJay = pkgs.writeShellScriptBin "start-jay" ((import ../../../../lib/local-vt-guard.nix) "Jay"
      + ''
        export XDG_CURRENT_DESKTOP=jay
        export XDG_SESSION_DESKTOP=jay
        export XDG_SESSION_TYPE=wayland
        export MOZ_ENABLE_WAYLAND=1
        export QT_QPA_PLATFORM=wayland
        export NIXOS_OZONE_WL=1
        export SDL_VIDEODRIVER=wayland
        export JAY_NO_REALTIME=1
        export XCURSOR_THEME=Adwaita
        export XCURSOR_SIZE=24
        export XCURSOR_PATH=${pkgs.adwaita-icon-theme}/share/icons:/run/current-system/sw/share/icons
        ${lib.optionalString (config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5") "export QT_IM_MODULE=fcitx"}
        exec ${lib.getExe jay} run
      '');
    portalActivation = pkgs.writeTextFile {
      name = "jay-portal-dbus-activation";
      destination = "/share/dbus-1/services/org.freedesktop.impl.portal.desktop.jay.service";
      text = ''
        [D-BUS Service]
        Name=org.freedesktop.impl.portal.desktop.jay
        Exec=${lib.getExe jay} portal
      '';
    };
  in {
    options.local.jay.package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.jay.overrideAttrs (old: {
        # CQ event waits are not necessarily storage I/O.
        # Remove when Jay negotiates NO_IOWAIT with fallback on unsupported kernels. Verify both paths and jay-package without this patch.
        patches = (old.patches or []) ++ [./no-iowait.patch];
      });
      description = "Jay compositor, portal, client commands and matching configuration schema.";
    };
    config = lib.mkIf config.local.features.jay.enable {
      environment.systemPackages = [jay startJay pkgs.adwaita-icon-theme];
      services.dbus.packages = [portalActivation];
      security.pam.services.swaylock = {};

      # GTK portal writes GSettings through dconf; without the writer service,
      # file chooser preferences fail to persist (ServiceUnknown).
      # Reads use the mapped database; the writer is D-Bus activated.
      programs.dconf.enable = true;
      xdg.portal = {
        enable = true;
        extraPortals = [jay pkgs.xdg-desktop-portal-gtk];
        config.jay = {
          default = ["gtk"];
          "org.freedesktop.impl.portal.ScreenCast" = ["jay"];
          "org.freedesktop.impl.portal.RemoteDesktop" = ["jay"];
          "org.freedesktop.impl.portal.Inhibit" = ["none"];
        };
      };
    };
  };

  flake.modules.homeManager.jay = {
    helpers,
    config,
    osConfig ? null,
    lib,
    pkgs,
    ...
  }: let
    screenshot = pkgs.writeShellApplication {
      name = "jay-screenshot";
      runtimeInputs = [pkgs.still pkgs.grim pkgs.slurp pkgs.wl-clipboard pkgs.coreutils];
      text = builtins.readFile ./jay-screenshot.sh;
    };
    # Application scopes are optional and distinct from Jay's own session.
    appPrefix = config.local.app2unit.scope.argv;
    # Native actions are data; one encoder owns the TOML boundary.
    inherit (config.local) jay;
    jayPackage =
      if osConfig == null
      then throw "Jay requires its NixOS session owner"
      else osConfig.local.jay.package;
    inherit (helpers) composition;
    exec = argv: {
      type = "exec";
      exec = argv;
    };
    privilegedExec = prog: args: {
      type = "exec";
      exec = {
        inherit prog args;
        privileged = true;
      };
    };
    named = name: "$" + name;
    # One ordered ring owns workspace identity, shortcut keys and neighbours.
    workspaceKeys = ["1" "2" "3" "4" "5" "6" "7" "8" "9" "0"];
    workspaceCount = builtins.length workspaceKeys;
    workspaces = assert lib.assertMsg (workspaceCount > 0 && lib.length (lib.unique workspaceKeys) == workspaceCount)
    "Jay workspace keys must be nonempty and unique";
      lib.imap0 (i: key: let
        n = i + 1;
      in {
        inherit key;
        name = toString n;
        next = toString (
          if n == workspaceCount
          then 1
          else n + 1
        );
        previous = toString (
          if n == 1
          then workspaceCount
          else n - 1
        );
      })
      workspaceKeys;
    workspaceAction = name: "workspace-${name}";
    workspaceRef = name: named (workspaceAction name);
    initialWorkspace = builtins.head workspaces;
    workspaceActions = lib.listToAttrs (map (entry:
        lib.nameValuePair (workspaceAction entry.name) [
          {
            type = "show-workspace";
            inherit (entry) name;
          }
          {
            type = "define-action";
            name = "next-workspace";
            action = workspaceRef entry.next;
          }
          {
            type = "define-action";
            name = "previous-workspace";
            action = workspaceRef entry.previous;
          }
        ])
      workspaces);
    workspaceBindings = lib.listToAttrs (lib.concatMap (entry: [
        (lib.nameValuePair "logo-${entry.key}" (workspaceRef entry.name))
        (lib.nameValuePair "logo-shift-${entry.key}" [
          {
            type = "move-to-workspace";
            inherit (entry) name;
          }
          (workspaceRef entry.name)
        ])
      ])
      workspaces);
    nativeScreenshot = pkgs.writeShellApplication {
      name = "jay-native-screenshot";
      runtimeInputs = [jayPackage pkgs.wl-clipboard pkgs.coreutils];
      text = builtins.readFile ./jay-native-screenshot.sh;
    };
    swaylock = self.packages.${pkgs.stdenv.hostPlatform.system}.swaylock;
    lock = {
      type = "exec";
      exec = {
        prog = lib.getExe swaylock;
        tag = "nixfiles-lock";
      };
    };
    shareOutputName = "${osConfig.networking.hostName}-share";
    nativeActions = {
      inherit lock;
      share-output-create = {
        type = "create-virtual-output";
        name = shareOutputName;
      };
      share-output-remove = {
        type = "remove-virtual-output";
        name = shareOutputName;
      };
    };
    desktopModeEntries = [
      {
        key = "m";
        label = "Mono";
        action = "toggle-mono";
      }
      {
        key = "p";
        label = "Focus parent";
        action = "focus-parent";
      }
      {
        key = "b";
        label = "Toggle bar";
        action = "toggle-bar";
      }
      {
        key = "t";
        label = "Toggle titles";
        action = "toggle-titles";
      }
      {
        key = "d";
        label = "Show compositing";
        action = "toggle-visualize-compositing";
      }
      {
        key = "s";
        label = "Scratch overlay";
        action = {
          type = "toggle-overlay";
          name = "scratch";
        };
      }
      {
        key = "h";
        label = "Hide overlays";
        action = "hide-overlays";
      }
      {
        key = "a";
        label = "Create mark";
        action = "create-mark";
      }
      {
        key = "j";
        label = "Jump to mark";
        action = "jump-to-mark";
      }
      {
        key = "o";
        label = "Create virtual output";
        action = "$share-output-create";
      }
      {
        key = "x";
        label = "Remove virtual output";
        action = "$share-output-remove";
      }
      {
        key = "Escape";
        label = "Cancel mode";
        action = "clear-modes";
      }
    ];
    normalBarColor = "#181825";
    desktopModeBarColor = "#454f84";
    modeTheme = color: {
      type = "set-theme";
      theme.bar-bg-color = color;
    };
    modeExit = modeTheme normalBarColor;
    # The pinned ShortcutFnBuilder cancels a latch before running its action.
    # Project that transition to the bar without querying state or adding a timer.
    modeAction = action:
      if action == "none"
      then action
      else [modeExit action];
    desktopModeHelp = exec [
      (lib.getExe' pkgs.libnotify "notify-send")
      "--app-name=Jay"
      "--expire-time=6000"
      "Desktop mode | blue bar = active; one shortcut or Escape to exit"
      (lib.concatMapStringsSep "\n" (entry: entry.key + "  " + entry.label) desktopModeEntries)
    ];
    nativeBindings = {
      logo-semicolon =
        [
          {
            type = "latch-mode";
            name = "desktop";
          }
          (modeTheme desktopModeBarColor)
        ]
        ++ lib.optional (helpers.featureEnabled "mako" config.local.features) desktopModeHelp;
      logo-ctrl-l = "$lock";
      logo-Print = privilegedExec (lib.getExe screenshot) ["full"];
    };
    allShortcuts =
      (composition.namedDisjoint {
        label = "jay-base-shortcuts";
        layers = [
          {
            name = "core";
            attrs = baseShortcuts;
          }
          {
            name = "workspace";
            attrs = workspaceBindings;
          }
          {
            name = "integration";
            attrs = jay.shortcuts;
          }
          {
            name = "native";
            attrs = nativeBindings;
          }
        ];
      }).merged;
    nativeMode.shortcuts =
      lib.mapAttrs (_: modeAction)
      (composition.namedDisjoint {
        label = "jay-desktop-mode";
        layers =
          [
            {
              name = "base";
              attrs = allShortcuts;
            }
          ]
          ++ map (entry: {
            name = "mode-" + entry.key;
            attrs.${entry.key} = entry.action;
          })
          desktopModeEntries;
      }).merged;
    outputSettings =
      lib.optional (jay.output != null) ({
          match.connector = jay.output.connector;
          mode = {inherit (jay.output) width height;};
          inherit (jay.output) scale;
        }
        // lib.optionalAttrs (jay.output.tearingMode != null) {
          tearing.mode = jay.output.tearingMode;
        })
      ++ [
        {
          name = "share";
          match.connector = "VO-${shareOutputName}";
          enabled = true;
          mode = {
            width = 1280;
            height = 720;
            refresh-rate = 60.0;
          };
        }
      ];
    baseShortcuts = {
      logo-h = "focus-left";
      logo-j = "focus-down";
      logo-k = "focus-up";
      logo-l = "focus-right";
      logo-shift-h = "move-left";
      logo-shift-j = "move-down";
      logo-shift-k = "move-up";
      logo-shift-l = "move-right";
      logo-d = "split-horizontal";
      logo-shift-v = "split-vertical";
      logo-shift-s = privilegedExec (lib.getExe screenshot) ["area"];
      Print = privilegedExec (lib.getExe nativeScreenshot) [];
      logo-Tab = "$next-workspace";
      logo-shift-Tab = "$previous-workspace";
      logo-f = "toggle-fullscreen";
      logo-u = "toggle-fullscreen";
      logo-c = "open-control-center";
      logo-shift-c = "close";
      logo-t = "toggle-floating";
      logo-q = "close";
      logo-ctrl-shift-q = "quit";
      ctrl-alt-F1 = {
        type = "switch-to-vt";
        num = 1;
      };
      ctrl-alt-F2 = {
        type = "switch-to-vt";
        num = 2;
      };
      ctrl-alt-F3 = {
        type = "switch-to-vt";
        num = 3;
      };
    };
    settings =
      {
        keymap = "    xkb_keymap {\n        xkb_keycodes { include \"evdev+aliases(qwerty)\" };\n        xkb_types    { include \"complete\"              };\n        xkb_compat   { include \"complete\"              };\n        xkb_symbols  { include \"pc+us+inet(evdev)\"     };\n    };\n    ";
        workspace-display-order = "sorted";
        show-bar = true;
        direct-scanout = true;
        tearing.mode = "variant3";
        vrr.mode = "never";
        on-graphics-initialized =
          [
            (exec ["${pkgs.dbus}/bin/dbus-update-activation-environment" "--systemd" "WAYLAND_DISPLAY" "XDG_CURRENT_DESKTOP" "XDG_SESSION_TYPE" "XDG_SESSION_DESKTOP" "XCURSOR_THEME" "XCURSOR_SIZE" "XCURSOR_PATH" "QT_IM_MODULE"])
          ]
          ++ jay.startupActions;
        xwayland.enabled = false;
        theme = {
          bg-color = "#1e1e2e";
          bar-bg-color = normalBarColor;
          bar-status-text-color = "#cdd6f4";
          border-width = 1;
          bar-height = 24;
          font = "Fira Code 11";
        };
        actions =
          (composition.namedDisjoint {
            label = "jay-named-actions";
            layers = [
              {
                name = "navigation";
                attrs = {
                  next-workspace = workspaceRef initialWorkspace.next;
                  previous-workspace = workspaceRef initialWorkspace.previous;
                };
              }
              {
                name = "workspace";
                attrs = workspaceActions;
              }
              {
                name = "native";
                attrs = nativeActions;
              }
            ];
          }).merged;
        shortcuts = allShortcuts;
        outputs = outputSettings;
        modes.desktop = nativeMode;
        workspaces.scratch.type = "overlay";
        clients = [
          {
            match.tag = lock.exec.tag;
            capabilities = ["session-lock" "layer-shell"];
          }
        ];
        device-config-filter = "new";
        auto-reload = false;
      }
      // lib.optionalAttrs (jay.idleLockMinutes != null) {
        idle = {
          minutes = jay.idleLockMinutes;
          grace-period.seconds = 5;
        };
        on-idle = "$lock";
      };
    render = import ./_toml.nix {inherit lib;};
  in {
    # Each integration contributes action data and owns its shortcut keys.
    options.local.jay = {
      startupActions = lib.mkOption {
        type = lib.types.listOf lib.types.anything;
        default = [];
      };
      shortcuts = lib.mkOption {
        type = lib.types.attrsOf (lib.types.uniq lib.types.anything);
        default = {};
      };
      applicationShortcuts = lib.mkOption {
        type = lib.types.attrsOf (lib.types.uniq (lib.types.listOf lib.types.str));
        default = {};
        description = "Single-owner non-privileged application argv by shortcut.";
      };
      idleLockMinutes = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "Opt-in native on-idle lock interval; null preserves existing idle policy.";
      };
      output = lib.mkOption {
        type = lib.types.nullOr (lib.types.submodule {
          options = {
            connector = lib.mkOption {type = lib.types.str;};
            width = lib.mkOption {type = lib.types.ints.positive;};
            height = lib.mkOption {type = lib.types.ints.positive;};
            scale = lib.mkOption {type = lib.types.float;};
            tearingMode = lib.mkOption {
              type = lib.types.nullOr (lib.types.enum ["never" "always" "variant1" "variant2" "variant3"]);
              default = null;
            };
          };
        });
        default = null;
      };
    };
    config = lib.mkIf config.local.features.jay.enable {
      home.packages = [pkgs.grim pkgs.slurp pkgs.wl-clipboard pkgs.wayland-utils swaylock];
      assertions = [
        {
          assertion = osConfig != null && osConfig.local.features.jay.enable && osConfig.security.pam.services ? swaylock;
          message = "Jay native controls require the NixOS Jay session and swaylock PAM integration.";
        }
      ];
      local.jay.shortcuts = lib.mkMerge [
        {
          logo-shift-r = lib.mkDefault "reload-config-toml";
          logo-ctrl-shift-r = "reload-config-toml";
        }
        (lib.mapAttrs (_: argv: exec (appPrefix ++ argv)) jay.applicationShortcuts)
      ];
      # Check ownership before forcing unrelated command paths in the encoder.
      xdg.configFile."jay/config.toml".text = builtins.seq allShortcuts (render settings);
    };
  };
}
