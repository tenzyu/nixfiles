{
  withPackageTest,
  inputs,
  stdenv,
  fetchurl,
  gitMinimal,
  ...
}: let
  stable = inputs.nixpkgs-stable.legacyPackages.${stdenv.hostPlatform.system};
  vis = fetchurl {
    url = "https://unpkg.com/vis-network@9.1.6/standalone/umd/vis-network.min.js";
    hash = "sha256-V2u4h3M+sBu1LudbkO9G2BhFTeX921thb7iimNMHyhI=";
  };
in
  withPackageTest "graphify" ./test.nix (stable.graphify.overridePythonAttrs (old: {
    # Remove when Graphify follows Nix inputs during build and refresh. Verify package-graphify and inspection without this patch.
    patches = (old.patches or []) ++ [./nix.patch];
    dependencies = old.dependencies ++ [stable.python3Packages.tree-sitter-grammars.tree-sitter-nix];
    # Avoid re-exec outside the wrapped Python environment.
    makeWrapperArgs = (old.makeWrapperArgs or []) ++ ["--set" "PYTHONHASHSEED" "0"];
    postFixup =
      (old.postFixup or "")
      + ''
        substitute ${./index.py} "$out/bin/graphify-index" \
          --replace-fail '@python@' '${stable.python3.interpreter}' \
          --replace-fail '@git@' '${gitMinimal}/bin/git' \
          --replace-fail '@checkout@' '${../../lib/agent_index}' \
          --replace-fail '@graphify@' "$out/bin/graphify"
        chmod +x "$out/bin/graphify-index"
        ln -s graphify-index "$out/bin/graphify-search"
      '';
    postPatch =
      (old.postPatch or "")
      + ''
        cp ${../../lib/nix_syntax.py} graphify/nix_syntax.py
        cp ${./nix.py} graphify/extractors/nix.py
        python - <<'PY'
        import base64
        from pathlib import Path
        html = Path("graphify/exporters/html.py")
        url = "${vis.url}"
        source = html.read_text()
        assert url in source
        html.write_text(source.replace(url, "data:text/javascript;base64," + base64.b64encode(Path("${vis}").read_bytes()).decode()))
        PY
      '';
  }))
