{
  withPackageTest,
  inputs,
  stdenv,
  ...
}:
withPackageTest "herdr" ./test.nix (inputs.llm-agents.packages.${stdenv.hostPlatform.system}.herdr)
