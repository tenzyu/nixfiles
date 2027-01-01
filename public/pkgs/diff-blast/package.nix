{
  withPackageTest,
  runCommand,
  gitMinimal,
  python3,
  callPackage,
  inputs,
  ...
}: let
  local = path: callPackage path {inherit inputs withPackageTest;};
  graph = local ../graphify/package.nix;
  cce = local ../code-context-engine/package.nix;
in
  withPackageTest "diff-blast" ./test.nix (runCommand "diff-blast" {passthru = {inherit cce graph;};} ''
    mkdir -p "$out/bin"
    substitute ${./blast.py} "$out/bin/diff-blast" \
      --replace-fail '@graphify-index@' '${graph}/bin/graphify-index' \
      --replace-fail '@cce-search@' '${cce}/bin/cce-search' \
      --replace-fail '@python@' '${python3.interpreter}' \
      --replace-fail '@git@' '${gitMinimal}/bin/git' \
      --replace-fail '@checkout@' '${../../lib/agent_index}'
    chmod +x "$out/bin/diff-blast"
  '')
