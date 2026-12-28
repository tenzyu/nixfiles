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
