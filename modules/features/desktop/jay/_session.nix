{
  lib,
  desktop,
  hm,
  package,
}: let
  # Parse only for inspection: fromTOML rejects derivation string contexts.
  # The actual Home Manager file retains its runtime store references.
  jay = builtins.fromTOML (builtins.unsafeDiscardStringContext desktop.jay);
  keys = jay.shortcuts;
  startup = map (action: action.exec) jay.on-graphics-initialized;
  privileged = action: builtins.isAttrs action && (action.privileged or false);
  # These are local integration contracts, not tests of upstream Jay.
  startupContract =
    builtins.length startup
    == 3
    && builtins.isList (builtins.elemAt startup 0)
    && lib.hasSuffix "/bin/dbus-update-activation-environment" (builtins.head (builtins.elemAt startup 0))
    && (builtins.elemAt startup 1)
    == {
      prog = "cclip-start";
      args = [];
      privileged = true;
    }
    && lib.hasSuffix "/bin/fcitx5" (builtins.elemAt startup 2).prog
    && (builtins.elemAt startup 2).args == ["-r"]
    && privileged (builtins.elemAt startup 2)
    && !((builtins.elemAt startup 2) ? tag)
    && keys.logo-ctrl-i.exec == builtins.elemAt startup 2
    && builtins.length (builtins.filter privileged startup) == 2
    && jay.clients
    == [
      {
        match.tag = "nixfiles-lock";
        capabilities = ["session-lock" "layer-shell"];
      }
    ];
  shortcutPrivileges =
    lib.attrNames (lib.filterAttrs (_: action:
        builtins.isAttrs action && privileged (action.exec or null))
      keys)
    == ["Print" "logo-Print" "logo-ctrl-i" "logo-shift-s"];
  workspaceContract =
    jay.workspace-display-order
    == "sorted"
    && jay.actions.next-workspace == "$workspace-2"
    && jay.actions.previous-workspace == "$workspace-10"
    && keys.logo-Tab == "$next-workspace"
    && keys.logo-shift-Tab == "$previous-workspace"
    && lib.all (n: let
      name = toString n;
      key = toString (
        if n == 10
        then 0
        else n
      );
      action = "$workspace-${name}";
      next = toString (
        if n == 10
        then 1
        else n + 1
      );
      prev = toString (
        if n == 1
        then 10
        else n - 1
      );
    in
      keys."logo-${key}"
      == action
      && keys."logo-shift-${key}"
      == [
        {
          type = "move-to-workspace";
          inherit name;
        }
        action
      ]
      && jay.actions."workspace-${name}"
      == [
        {
          type = "show-workspace";
          inherit name;
        }
        {
          type = "define-action";
          name = "next-workspace";
          action = "$workspace-${next}";
        }
        {
          type = "define-action";
          name = "previous-workspace";
          action = "$workspace-${prev}";
        }
      ]) (lib.range 1 10);
  appPrefix = [
    (builtins.unsafeDiscardStringContext (lib.getExe (package "app2unit")))
    "-t"
    "scope"
    "-s"
    "app.slice"
    "-C"
    "--"
  ];
  appCommandPrefix = lib.concatStringsSep " " appPrefix;
  applicationScopes =
    hm.local.features.app2unit.enable
    && keys.logo-b.exec == (appPrefix ++ ["firefox"])
    && keys.logo-o.exec == (appPrefix ++ ["osu-lazer"])
    && lib.init keys.logo-Return.exec == appPrefix
    && lib.hasSuffix "/bin/alacritty" (lib.last keys.logo-Return.exec)
    && lib.all (
      key:
        lib.elem "-run-command" keys.${key}.exec
        && lib.elem "${appCommandPrefix} {cmd}" keys.${key}.exec
        && lib.elem "-run-shell-command" keys.${key}.exec
        && lib.elem "${appCommandPrefix} {terminal} -e {cmd}" keys.${key}.exec
    ) ["logo-space" "logo-r"];
in {
  neko5-jay-controls = desktop.jayControls;
  presentation =
    jay.direct-scanout
    && jay.tearing.mode == "variant3"
    && (builtins.head jay.outputs).tearing.mode == "variant2"
    && (builtins.head jay.outputs).match.connector == "eDP-1"
    && (builtins.head jay.outputs).mode
    == {
      width = 1366;
      height = 768;
    }
    && (builtins.head jay.outputs).scale == 1.0
    && jay.vrr.mode == "never"
    && !jay.xwayland.enabled;
  clipboard-ime =
    desktop.alacrittyOsc52
    == "OnlyCopy"
    && desktop.herdrReusesStock
    && keys.logo-v.exec == ["cclip-picker"]
    && lib.hasSuffix "/bin/fcitx5-remote" (builtins.head keys.logo-i.exec)
    && keys.logo-ctrl-i.exec.privileged
    && keys.logo-shift-s.exec.privileged
    && keys.Print.exec.privileged
    && builtins.tail keys.logo-i.exec == ["-t"]
    && startupContract
    && shortcutPrivileges;
  workspace-cycle = workspaceContract;
  application-scopes = applicationScopes && desktop.applicationScopeIsolation;
}
