{pkgs, ...}: {
  nativeBuildInputs = [pkgs.python3];
  script = ''
    grep -Fx 'Addon=karukan' "$root/share/fcitx5/inputmethod/karukan.conf"
    grep -Fx 'Library=karukan' "$root/share/fcitx5/addon/karukan.conf"

    env -u LD_LIBRARY_PATH -u LD_PRELOAD python3 - "$root/lib/fcitx5/karukan.so" <<'PY'
    import ctypes
    import sys

    factory = ctypes.CDLL(sys.argv[1]).fcitx_addon_factory_instance
    factory.restype = ctypes.c_void_p
    if not factory():
        sys.exit("Karukan returned a null Fcitx5 addon factory")
    PY
  '';
}
