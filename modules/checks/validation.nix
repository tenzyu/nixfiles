{...}: {
  perSystem = {
    pkgs,
    lib,
    config,
    system,
    ...
  }: let
    root = ../..;
    markdown = lib.fileset.fileFilter (file: file.hasExt "md") root;
    pages = lib.fileset.toSource {
      inherit root;
      fileset = markdown;
    };
    # Lychee needs the existence of non-Markdown targets, not their contents.
    destinations =
      map (path: lib.path.removePrefix root path)
      (lib.fileset.toList (lib.fileset.difference root markdown));
    deferredChecks = lib.mapAttrs (_: entry: {inherit (entry) reason runBy;}) config.deferredChecks;
    patched = lib.attrNames config.patchedChecks;
    registeredChecks = removeAttrs config.checks ["validation"];
    drvPaths = lib.mapAttrsToList (name: check: {
      inherit name;
      inherit (check) drvPath;
    });
    focusedChecks = removeAttrs registeredChecks (lib.attrNames deferredChecks);
    # Select by name before forcing derivations. Fleet-only checks can evaluate
    # both systems, even when their result is a single empty output.
    forHost = host: checks:
      pkgs.linkFarm "validation-${host}" ({
          inherit (focusedChecks) formatting architecture docs;
          host-policy = config.hostPolicies.${host};
        }
        // lib.genAttrs checks (name: focusedChecks.${name}));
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
        docs =
          pkgs.runCommand "documentation-links" {
            nativeBuildInputs = [pkgs.lychee pkgs.jq];
            # Lychee initializes its TLS client even for an offline link check.
            SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          } ''
            cp -r ${pages}/. .
            chmod -R u+w .
            while IFS= read -r -d "" path; do
              mkdir -p -- "$(dirname -- "$path")"
              touch -- "$path"
            done < <(jq -j '.[] | ., "\u0000"' ${pkgs.writeText "link-targets.json" (builtins.toJSON destinations)})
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
                neko5 = forHost "neko5" [
                  "alacritty-config"
                  "application-scope-artifacts"
                  "cache-producer"
                  "capture-artifacts"
                  "cclip-data-control"
                  "cclip-start"
                  "desktop-mime"
                  "fzf-search"
                  "jay-actions"
                  "jay-composition"
                  "jay-config-schema"
                  "jay-package"
                  "kernel-recipes"
                  "kernel-tools"
                  "mako-config"
                  "neko5-dbus-activation-fixtures"
                  "neko5-ucsi-recovery"
                  "neko5-usb-policy"
                  "notification-activation"
                  "phoenix-runtime"
                  "preservation"
                  "resolver-lifecycle"
                  "rofi-config"
                  "splitcast-runtime"
                  "steam-gaming"
                  "sysman-config"
                ];
                neko7 = forHost "neko7" [
                  "agent-harness-core"
                  "codex-headroom"
                  "codex-rtk-artifacts"
                  "game-backup-minecraft"
                  "game-server-cli"
                  "headroom"
                  "neko7-mcp-measurement"
                  "network-authority"
                  "retain-neko5"
                  "t3-antigravity"
                  "t3-serve"
                  "workload-admission"
                  "workload-images"
                ];
                standard = pkgs.linkFarm "validation-standard" (removeAttrs focusedChecks patched);
                patched = pkgs.linkFarm "validation-patched" config.patchedChecks;
                stateful =
                  pkgs.linkFarm "validation-stateful" (lib.mapAttrs (_: entry: entry.check)
                    (lib.filterAttrs (_: entry: entry.runBy == "stateful") config.deferredChecks));
                evalGroups = {
                  framework = drvPaths {inherit (registeredChecks) framework;};
                  remaining = drvPaths (removeAttrs registeredChecks ["framework"]);
                };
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
