{pkgs, ...}: {
  nativeBuildInputs = [pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    export CCE_EMBED_PARALLEL=0
    mkdir native
    (cd native && timeout 240 ${pkgs.python3}/bin/python3 ${./test-nix.py} "$root/bin/cce")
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
    echo 'def untracked_lotus(): pass' > local.py
    echo cobalt_only_text > misc.txt
    git add misc.txt
    for term in untracked_lotus cobalt_only_text; do
      "$root/bin/cce-search" "$term" > ../miss
      grep -F 'Semantic matches in selected tracked files' ../miss
      grep -F 'rg -n -F -- TERM PATH' ../miss
      if grep -E 'local.py:|misc.txt:' ../miss; then exit 1; fi
    done
    git mv sample.nix renamed.nix
    echo '{ newFeature = true; }' > renamed.nix
    ${pkgs.python3}/bin/python3 ${./test-search.py} "$root/bin/cce-search"
    cd ../../b/project
    git init -q
    mkdir lib
    echo '{ selected = import (lib/entry.nix); services = { aurora = { port = 4242; }; }; }' > default.nix
    echo '{ ok = true; }' > lib/entry.nix
    git add default.nix lib/entry.nix
    "$root/bin/cce-search" --top-k 1 services.aurora.port > ../result
    grep -F '1. default.nix:' ../result
    if grep -E '^[[:space:]]*2[.] ' ../result; then exit 1; fi
    git rm -q --cached default.nix lib/entry.nix
    echo 'let isolated = true; in isolated' > second.nix
    git add second.nix
    "$root/bin/cce-search" exampleFeature > ../result
    grep -F second.nix ../result
    if grep -F renamed.nix ../result; then exit 1; fi
    touch justfile lib/justfile lib/guest.just
    git add justfile lib/justfile lib/guest.just
    extensions=(toml yaml yml cs csproj cpp c h sql svelte vue json)
    for ext in "''${extensions[@]}"; do
      echo "multiLanguageFixture$ext" > "probe.$ext"
      git add "probe.$ext"
    done
    for private in package-lock.json pnpm-lock.yaml .env.json secrets.json; do
      echo forbiddenFixture > "$private"
      git add "$private"
    done
    truncate -s 1048577 oversized.json
    ln -s probe.json link.json
    git add oversized.json link.json
    ${pkgs.python3}/bin/python3 -I - "''${extensions[@]}" <<'PY'
    from pathlib import Path
    import sys

    sys.path.insert(0, "${../../lib/agent_index}")
    from checkout import copy_sources

    project = Path("../copied")
    copy_sources("git", Path.cwd(), project)
    expected = {"second.nix", *(f"probe.{ext}" for ext in sys.argv[1:])}
    expected.update({"justfile", "lib/justfile", "lib/guest.just"})
    copied = {str(path.relative_to(project)) for path in project.rglob("*") if path.is_file()}
    assert copied == expected, copied ^ expected
    PY
    "$root/bin/cce-search" --index-only
    "$root/bin/cce-search" --top-k 30 multiLanguageFixture > ../hits
    for ext in "''${extensions[@]}"; do
      grep -F "probe.$ext:" ../hits
    done
    if grep -E 'forbiddenFixture|oversized' ../hits; then exit 1; fi
  '';
}
