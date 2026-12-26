{self, ...}: {
  perSystem = {
    pkgs,
    lib,
    config,
    workloadPlan,
    system,
    ...
  }: let
    deferredChecks =
      {
        multi-machine-lab = "Compute integration VM";
        platform-services = "Compute integration VM";
        workload-lifecycle = "Compute workload lifecycle VM";
        tailnet-ingress = "Compute network integration VM";
        compute-host-container = "Compute host container integration VM";
        neko7-mcp-vm = "MCP backend and storage lifecycle VM";
        codex-rtk = "Codex system hook VM integration";
        splitcast-configs = "Upstream SplitCast binary selfcheck and configuration validation (on demand)";
        neko5-dbus-activation-contract = "Full neko5 profile activation coverage (also required by the system build)";
      }
      // lib.listToAttrs (map (entry: lib.nameValuePair entry.check "${entry.name} workload VM") workloadPlan);
    patched = [
      "application-scope-artifacts"
      "clipboard-artifacts"
      "jay-package"
      "operator-interface"
      "package-operator-rom"
    ];
    registeredChecks = removeAttrs config.checks ["validation"];
    unknownDeferred = lib.subtractLists (lib.attrNames registeredChecks) (lib.attrNames deferredChecks);
    focusedChecks = assert lib.assertMsg (unknownDeferred == []) ("Unknown deferred checks: " + builtins.toJSON unknownDeferred);
      removeAttrs registeredChecks (lib.attrNames deferredChecks);
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      ci-plan = pkgs.runCommand "ci-plan" {nativeBuildInputs = [pkgs.gitMinimal pkgs.python3];} ''
        python3 -B ${../../scripts/ci}/test_plan.py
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
          lychee --offline --root-dir "$PWD" '**/*.md'
          touch "$out"
        '';

      validation = (pkgs.linkFarm "nixfiles-validation" (lib.mapAttrsToList (name: path: {
          inherit name path;
        })
        focusedChecks)).overrideAttrs (old: {
        passthru =
          (old.passthru or {})
          // {
            standard = pkgs.linkFarm "validation-standard" (removeAttrs focusedChecks patched);
            patched = pkgs.linkFarm "validation-patched" (lib.genAttrs patched (name: focusedChecks.${name}));
            plan = {
              focused = lib.attrNames focusedChecks;
              deferred = deferredChecks;
            };
          };
      });
    };
  };
}
