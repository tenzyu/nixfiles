{
  withPackageTest,
  inputs,
  stdenv,
  lib,
  fetchurl,
  linkFarm,
  gitMinimal,
  coreutils,
}: let
  python = inputs.nixpkgs-stable.legacyPackages.${stdenv.hostPlatform.system}.python3Packages;
  model = linkFarm "bge-small-en-v1.5" (lib.mapAttrs (name: hash:
    fetchurl {
      url = "https://huggingface.co/Qdrant/bge-small-en-v1.5-onnx-Q/resolve/aa8f8b060edb00e03bfdd08813a2949946c8ba55/${name}";
      inherit hash;
    }) {
    "config.json" = "sha256-E1grzy7/yFt789P1Uy5oa8HJzoa7AJ0Q8Owzy+kimd0=";
    "model_optimized.onnx" = "sha256-UfG9Ct3W6FnkLCyAIaXlRhOFu2dqZJ9LJpqkRUSfJDE=";
    "special_tokens_map.json" = "sha256-XVtmLkIeqfrAdRdLsGiO4NlDFpmQC5BmKs1EsqNQUDo=";
    "tokenizer.json" = "sha256-0kGmDV6PBMwbKz6e96SSGye/Um2fYFCrkPkmeh+eXGY=";
    "tokenizer_config.json" = "sha256-CynHv8iJ5Ts22d0+aG3UMA9lJREOqpjHal2vzrICn1M=";
  });
in
  withPackageTest "code-context-engine" ./test.nix (python.buildPythonApplication rec {
    pname = "code-context-engine";
    version = "0.4.26";
    pyproject = true;
    src = fetchurl {
      url = "mirror://pypi/c/code_context_engine/code_context_engine-${version}.tar.gz";
      hash = "sha256-JMctL5DxrEMTfUDIDXqs/eHrvNiNxXsOgTG8PStJkyA=";
    };
    build-system = [python.setuptools];
    dependencies = with python;
      [
        click
        pyyaml
        sqlite-vec
        numpy
        tree-sitter
        watchdog
        mcp_1
        httpx
        fastapi
        uvicorn
        aiohttp
        psutil
        fastembed
      ]
      ++ (with python.tree-sitter-grammars; [
        tree-sitter-nix
        tree-sitter-python
        tree-sitter-javascript
        tree-sitter-typescript
        tree-sitter-tsx
        tree-sitter-php
        tree-sitter-go
        tree-sitter-rust
        tree-sitter-java
        tree-sitter-c-sharp
      ]);
    # Remove when CCE discovers pinned grammars and refreshes incremental imports. Verify package-code-context-engine without this patch.
    patches = [./grammars.patch];
    postPatch = ''
      cp ${../../lib/nix_syntax.py} src/context_engine/nix_syntax.py
      cp ${./nix_index.py} src/context_engine/nix_index.py
      substituteInPlace src/context_engine/indexer/embedder.py \
        --replace-fail 'TextEmbedding(resolved, cache_dir=str(cache_dir))' \
          'TextEmbedding(resolved, threads=2, specific_model_path="${model}", local_files_only=True)'
      # Avoid padding 64 short bindings to the longest file in their batch.
      substituteInPlace src/context_engine/indexer/pipeline.py \
        --replace-fail 'emb.embed(batch_chunks, progress_fn=embed_progress_fn)' \
          'emb.embed(sorted(batch_chunks, key=lambda c: len(c.content)), batch_size=8, progress_fn=embed_progress_fn)'
      substituteInPlace src/context_engine/cli.py \
        --replace-fail '    _show_update_notice()' '    return' \
        --replace-fail '    n_files = len(result.indexed_files)' $'    if result.errors:\n        raise click.ClickException("Index incomplete")\n    n_files = len(result.indexed_files)'
    '';
    postInstall = ''
      substitute ${./search.py} "$out/bin/cce-search" \
        --replace-fail '@git@' '${lib.getExe gitMinimal}' \
        --replace-fail '@checkout@' '${../../lib/agent_index}' \
        --replace-fail '@site@' "$out/${python.python.sitePackages}" \
        --replace-fail '@cp@' '${coreutils}/bin/cp' \
        --replace-fail '@cce@' "$out/bin/cce"
      sed -i '1i#!${python.python.interpreter} -I' "$out/bin/cce-search"
      chmod +x "$out/bin/cce-search"
    '';
    makeWrapperArgs = ["--set" "HF_HUB_OFFLINE" "1" "--set" "CCE_EMBED_BACKEND" "fastembed"];
    meta.mainProgram = "cce";
    meta.license = lib.licenses.mit;
  })
