{inputs, ...}: {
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
    caches = builtins.fromJSON (builtins.readFile ../features/nix/shared-caches.json);
    tiers = ["t0" "t1" "t2" "t3"];
    hosts = ["neko5" "neko7"];
    # Keep placement independent of derivation values. Even evaluating an
    # unrelated fleet check can force both NixOS configurations.
    registry =
      lib.mapAttrs (name: meta: let
        private = config.patchedChecks ? ${name};
      in {
        inherit (meta) tier host caches paths;
        kvm = meta.kvm || lib.elem (deferredChecks.${name}.runBy or "") ["stateful" "compute-host"];
        trust =
          if private
          then "private-relay"
          else "public";
        runBy =
          if private
          then "patched"
          else deferredChecks.${name}.runBy or "standard";
      })
      config.relayChecks;
    conflicts = lib.intersectLists patched (lib.attrNames deferredChecks);
    validRegistry =
      lib.assertMsg (lib.attrNames registry == lib.attrNames registeredChecks)
      "Relay metadata must correspond exactly to registered checks"
      && lib.assertMsg (conflicts == []) ("Checks both deferred and patched: " + builtins.toJSON conflicts)
      && lib.all lib.id (lib.mapAttrsToList (name: meta:
          lib.assertMsg (lib.elem meta.tier tiers && (meta.paths == [] || lib.elem meta.tier ["t2" "t3"]))
          "Invalid relay placement for ${name}")
        registry)
      && builtins.deepSeq registry true;
    select = matches: lib.filterAttrs (name: _: matches registry.${name});
    # Remove the local-only targets from both the planner and its aggregate builds.
    ciPlaceholder = inputs.agent-harness.ciPlaceholder or false;
    ciExcluded = lib.optionals ciPlaceholder ["agent-harness-core" "codex-rtk-artifacts" "codex-rtk" "t3-antigravity"];
    ciChecks = removeAttrs registeredChecks ciExcluded;
    publicTier = tier: select (meta: meta.trust == "public" && meta.tier == tier);
    # A host-only change still needs the repository-wide static checks.
    sharedStatic = lib.genAttrs ["formatting" "architecture" "docs"] (_: {tier = "t0";});
    scoped = host: checks:
      (select (meta: meta.host == host) checks)
      // builtins.intersectAttrs sharedStatic checks
      // lib.optionalAttrs (checks ? host-policy) {host-policy = config.hostPolicies.${host};};
    hostFarms = lib.genAttrs hosts (host: pkgs.linkFarm "validation-${host}" (scoped host focusedChecks));
    scopedTier = host: tier:
      pkgs.linkFarm "validation-${tier}-${host}" (scoped host (publicTier tier ciChecks));
    tierFarms =
      lib.genAttrs tiers (tier:
        pkgs.linkFarm "validation-${tier}" (publicTier tier ciChecks))
      // lib.concatMapAttrs (host: _: {
        "t0-${host}" = scopedTier host "t0";
        "t1-${host}" = scopedTier host "t1";
      })
      config.hostPolicies;
  in {
    options = {
      relayChecks = lib.mkOption {
        description = "Optional CI placement beside perSystem.checks. Trust and runner follow the registration.";
        default = {};
        type = lib.types.attrsOf (lib.types.submodule {
          options = {
            tier = lib.mkOption {
              type = lib.types.enum tiers;
              default = "t1";
            };
            host = lib.mkOption {
              type = lib.types.enum (["fleet"] ++ hosts);
              default = "fleet";
            };
            caches = lib.mkOption {
              type = lib.types.uniq (lib.types.listOf (lib.types.enum (lib.attrNames caches)));
              default = ["numtide"];
            };
            kvm = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            paths = lib.mkOption {
              type = lib.types.uniq (lib.types.listOf lib.types.nonEmptyStr);
              default = [];
            };
          };
        });
      };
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
    config.relayChecks = lib.mkIf (system == "x86_64-linux") (lib.mkMerge [
      (lib.genAttrs (lib.attrNames registeredChecks) (_: {}))
      (lib.mapAttrs (_: entry:
          lib.optionalAttrs (entry.runBy == "compute-host") {
            host = "neko7";
            tier = "t2";
          })
        deferredChecks)
      sharedStatic
      {
        framework.tier = "t0";
        host-policy.tier = "t0";
        composition-diagnostics.tier = "t0";
        iets-client.tier = "t0";
        operator-interface.tier = "t2";
        operator-substitution.tier = "t2";
        neovim = {
          tier = "t3";
          paths = ["modules/features/neovim/"];
        };
        yazi = {
          tier = "t3";
          paths = ["modules/features/yazi.nix" "modules/features/yazi/"];
        };
        iets-smoke = {
          tier = "t3";
          paths = ["modules/features/iets/"];
        };
        splitcast-configs = {
          paths = ["modules/features/splitcast/"];
          tier = "t3";
          caches = ["numtide" "splitcast"];
        };
      }
      (lib.mapAttrs (_: meta: {host = "neko5";} // meta) {
        alacritty-config = {tier = "t2";};
        application-scope-artifacts = {tier = "t3";};
        cache-producer = {};
        capture-artifacts = {caches = ["numtide" "splitcast"];};
        cclip-data-control = {tier = "t2";};
        cclip-start = {};
        desktop-mime = {};
        fzf-search = {};
        jay-actions = {};
        jay-composition = {tier = "t0";};
        jay-config-schema = {tier = "t0";};
        jay-package = {tier = "t3";};
        kernel-recipes = {};
        kernel-tools = {};
        mako-config = {};
        neko5-dbus-activation-contract = {
          paths = ["modules/features/dbus-activation-guard/" "modules/checks/desktop/neko5-desktop.nix" "modules/hosts/neko5/"];
          tier = "t3";
        };
        neko5-dbus-activation-fixtures = {};
        neko5-state-test = {
          paths = ["modules/hosts/neko5/system/disk.nix" "modules/hosts/neko5/system/preservation.nix"];
          tier = "t2";
        };
        neko5-ucsi-recovery = {};
        neko5-usb-policy = {};
        notification-activation = {};
        phoenix-runtime = {
          paths = ["modules/features/discord-phoenix.nix" "modules/checks/desktop/discord-phoenix.nix"];
          tier = "t3";
        };
        preservation = {};
        resolver-lifecycle = {};
        rofi-config = {};
        splitcast-runtime = {caches = ["numtide" "splitcast"];};
        steam-gaming = {};
        sysman-config = {};
      })
      (lib.mapAttrs (_: meta: {host = "neko7";} // meta) {
        agent-harness-core = {};
        codex-headroom = {tier = "t2";};
        codex-rtk = {
          kvm = true;
          paths = ["modules/features/codex/" "modules/features/agent-harness/" "modules/checks/compute/codex-rtk.nix"];
          tier = "t3";
        };
        codex-rtk-artifacts = {};
        game-backup-minecraft = {};
        game-server-cli = {};
        headroom = {tier = "t2";};
        neko7-mcp-measurement = {};
        neko7-mcp-vm = {tier = "t2";};
        network-authority = {tier = "t0";};
        retain-neko5 = {};
        t3-antigravity = {tier = "t2";};
        t3-serve = {};
        workload-admission = {};
        workload-images = {};
      })
    ]);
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

        validation = assert validRegistry;
          (pkgs.linkFarm "nixfiles-validation" (lib.mapAttrsToList (name: path: {
              inherit name path;
            })
            focusedChecks)).overrideAttrs (old: {
            passthru =
              (old.passthru or {})
              // {
                inherit (hostFarms) neko5 neko7;
                tiers = tierFarms;
                relayManifest = {
                  inherit caches;
                  checks = removeAttrs registry ciExcluded;
                  scopes = lib.genAttrs hosts (host: lib.attrNames (scoped host ciChecks));
                  fullPaths = ["flake.lock" "flake.nix" "modules/checks/validation.nix"];
                  artifacts = removeAttrs config.checks.workload-images.artifacts (lib.optional ciPlaceholder "neko7-t3-runtime");
                  inherit (config.checks.workload-images) imagePaths workloads;
                };
                patched = pkgs.linkFarm "validation-patched" config.patchedChecks;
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
