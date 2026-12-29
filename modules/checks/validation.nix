{self, ...}: {
  perSystem = {
    pkgs,
    lib,
    config,
    system,
    ...
  }: let
    deferredChecks = lib.mapAttrs (_: entry: {inherit (entry) reason runBy;}) config.deferredChecks;
    patched = lib.attrNames config.patchedChecks;
    registeredChecks = removeAttrs config.checks ["validation"];
    focusedChecks = removeAttrs registeredChecks (lib.attrNames deferredChecks);
    conflicts = lib.intersectLists patched (lib.attrNames deferredChecks);
  in {
    options = {
      deferredChecks = lib.mkOption {
        default = {};
        type = lib.types.attrsOf (lib.types.submodule {
          options = {
            check = lib.mkOption {type = lib.types.package;};
            runBy = lib.mkOption {
              type = lib.types.enum ["stateful" "compute-host" "neko5-system" "on-demand"];
              description = "Job, host build or manual invocation responsible for the check.";
            };
            reason = lib.mkOption {type = lib.types.nonEmptyStr;};
          };
        });
        description = "Individually runnable checks excluded from the aggregate, with their reasons.";
      };
      patchedChecks = lib.mkOption {
        default = {};
        type = lib.types.lazyAttrsOf lib.types.package;
        description = "Focused checks that use the patched import store in CI.";
      };
    };
    config.checks = lib.mkMerge [
      (lib.mapAttrs (_: entry: entry.check) config.deferredChecks)
      config.patchedChecks
      (lib.optionalAttrs (system == "x86_64-linux") {
        ci-plan = pkgs.runCommand "ci-plan" {nativeBuildInputs = [pkgs.gitMinimal pkgs.python3];} ''
          python3 -B ${../../operations/ci-selection}/test_plan.py
          touch "$out"
        '';

        # The pinned nixpkgs package owns Markdown parsing and local URL resolution.
        docs =
          pkgs.runCommand "documentation-links" {
            nativeBuildInputs = [pkgs.lychee];
            # Lychee initializes its TLS client even for an offline link check.
            SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          } ''
            cd ${self}
            lychee --offline --hidden --include-fragments=anchor-only --root-dir "$PWD" '**/*.md'
            check_index() {
              local index=$1
              shift
              lychee --offline --dump --root-dir "$PWD" "$index" > "$TMPDIR/links"
              for page in "$@"; do
                grep -Fxq "file://$PWD/$page" "$TMPDIR/links" || {
                  echo "Link $page from $index" >&2
                  exit 1
                }
              done
            }
            shopt -s globstar nullglob
            check_index docs/README.md docs/{human,agent}/README.md
            check_index docs/human/README.md docs/human/cookbook/**/*.md
            check_index docs/agent/README.md docs/agent/{adr,memory,playbooks}/**/*.md
            touch "$out"
          '';

        validation = assert lib.assertMsg (conflicts == []) ("Checks both deferred and patched: " + builtins.toJSON conflicts);
          (pkgs.linkFarm "nixfiles-validation" (lib.mapAttrsToList (name: path: {
              inherit name path;
            })
            focusedChecks)).overrideAttrs (old: {
            passthru =
              (old.passthru or {})
              // {
                standard = pkgs.linkFarm "validation-standard" (removeAttrs focusedChecks patched);
                patched = pkgs.linkFarm "validation-patched" config.patchedChecks;
                stateful =
                  pkgs.linkFarm "validation-stateful" (lib.mapAttrs (_: entry: entry.check)
                    (lib.filterAttrs (_: entry: entry.runBy == "stateful") config.deferredChecks));
                plan = {
                  focused = lib.attrNames focusedChecks;
                  inherit patched;
                  deferred = deferredChecks;
                };
              };
          });
      })
    ];
  };
}
