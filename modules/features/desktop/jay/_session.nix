{
  lib,
  daily,
  capture,
  applicationShortcuts,
  prefix,
  idle,
  unscoped,
}: let
  keys = daily.shortcuts;
  startup = map (action: action.exec) daily.on-graphics-initialized;
  privileged = command: builtins.isAttrs command && (command.privileged or false);
  lock = daily.actions.lock.exec;
  # Follow the emitted workspace references through both wraparound edges.
  follow = key: direction: let
    actions = daily.actions.${lib.removePrefix "$" keys.${key}};
  in
    (lib.findFirst (a: a.type == "define-action" && a.name == direction) null actions).action;
  rofi = key: let
    scoped = keys.${key}.exec;
    plain = unscoped.shortcuts.${key}.exec;
    command = lib.escapeShellArgs prefix;
  in
    lib.elem "${command} {cmd}" scoped
    && lib.elem "${command} {terminal} -e {cmd}" scoped
    && !(lib.elem "-run-command" plain)
    && !(lib.elem "-run-shell-command" plain);
in
  follow "logo-0" "next-workspace"
  == keys.logo-1
  && follow "logo-1" "previous-workspace" == keys.logo-0
  && follow "logo-1" "next-workspace" == keys.logo-2
  && lib.hasSuffix "/bin/app2unit" (builtins.head prefix)
  && lib.all (key:
    unscoped.shortcuts.${key}.exec
    == applicationShortcuts.${key}
    && keys.${key}.exec == prefix ++ applicationShortcuts.${key})
  (lib.attrNames applicationShortcuts)
  && lib.all rofi ["logo-space" "logo-r"]
  && lib.filter privileged startup
  == lib.optional capture {
    prog = "cclip-start";
    args = [];
    privileged = true;
  }
  ++ [keys.logo-ctrl-i.exec]
  && lib.attrNames (lib.filterAttrs (_: action: privileged (action.exec or null)) keys)
  == ["Print" "logo-Print" "logo-ctrl-i" "logo-shift-s"]
  && !privileged lock
  && lib.hasSuffix "/bin/swaylock" lock.prog
  && daily.clients
  == [
    {
      match.tag = lock.tag;
      capabilities = ["session-lock" "layer-shell"];
    }
  ]
  && idle.on-idle == "$lock"
  && idle.idle.minutes == 10
  && builtins.removeAttrs idle ["on-idle" "idle"] == daily
