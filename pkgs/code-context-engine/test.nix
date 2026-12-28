{pkgs, ...}: {
  nativeBuildInputs = [pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    mkdir -p native/lib
    (
      cd native
      echo '{ title = "日本語"; }' > lib/default.nix
      printf '%s\n' '{' ' imports = [ ./lib ];' ' services.solarEngine.enable = true;' '}' > main.nix
      "$root/bin/cce" index
      "$root/bin/cce" search solarEngine | grep -F 'services.solarEngine.enable'
      echo '{ title = "変更"; }' > lib/default.nix
      "$root/bin/cce" index
      ${pkgs.python3}/bin/python3 - <<'PY'
    import os, pathlib, sqlite3
    graph, = pathlib.Path(os.environ["HOME"]).rglob("graph.db")
    with sqlite3.connect(graph) as db:
        assert db.execute("""
          SELECT src.file_path, dst.file_path FROM edges e
          JOIN nodes src ON src.id = e.source_id JOIN nodes dst ON dst.id = e.target_id
          WHERE e.edge_type = 'imports'
        """).fetchall() == [('main.nix', 'lib/default.nix')]
    PY
    )
    mkdir -p a/project b/project
    cd a/project
    git init -q
    cat > sample.nix <<'NIX'
    {
      title = "日本語";
      imports = [ ./other.nix ];
      exampleFeature = true;
    }
    NIX
    echo 'exampleFeature = "excluded";' > private.nix
    ln -s private.nix external.nix
    mkdir secrets
    cp private.nix secrets/token.nix
    git add sample.nix external.nix secrets/token.nix
    "$root/bin/cce-search" exampleFeature > ../result
    grep -F 'exampleFeature = true;' ../result
    if grep -E 'private.nix|external.nix|token.nix' ../result; then exit 1; fi
    git mv sample.nix renamed.nix
    echo '{ newFeature = true; }' > renamed.nix
    ${pkgs.python3}/bin/python3 ${./test-search.py} "$root/bin/cce-search"
    cd ../../b/project
    git init -q
    echo 'let isolated = true; in isolated' > second.nix
    git add second.nix
    "$root/bin/cce-search" exampleFeature > ../result
    grep -F second.nix ../result
    if grep -F renamed.nix ../result; then exit 1; fi
  '';
}
