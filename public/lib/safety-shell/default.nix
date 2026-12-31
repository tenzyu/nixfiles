{
  coreutils,
  python3,
  replaceVars,
  native ? ./native.py,
  util-linux,
}:
replaceVars ./operations.sh {
  inherit coreutils python3 util-linux;
  inherit native;
}
