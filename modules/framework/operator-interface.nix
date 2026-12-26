{
  lib,
  options,
  self,
  ...
}: let
  domain = (import ../../lib/operator/feature-inventory.nix {inherit lib;}) {
    flake = self;
    hostDefinitions = options.configurations.nixos.definitionsWithLocations;
    homeDefinitions = options.configurations.homeManager.definitionsWithLocations;
    # flake is a submodule option; the outer definitions retain the original
    # declaration locations, unlike the synthetic evaluated module wrappers.
    moduleDefinitions = options.flake.definitionsWithLocations;
  };
  # The canonical local registrations and both evaluated scopes must be
  # navigable. Native origins are read from a real NixOS/HM evaluation.
  matches = scope:
    lib.any (row:
      row.configuration
      == "neko5"
      && row.scope == scope
      && row.feature == "jay"
      && row.originPath
      == (
        if scope == "system"
        then ["nixos" "neko5" "system" "jay"]
        else ["nixos" "neko5" "home" "tenzyu" "jay"]
      )
      && row.enabled
      && lib.elem "modules/hosts/neko5/configuration.nix" row.sources.selection
      && lib.elem "modules/features/desktop/jay.nix" row.sources.registration
      && (scope
        != "home"
        || (row.user
          == "tenzyu"
          && lib.elem "modules/features/desktop/integrations/jay-cclip.nix" row.sources.registration)))
    domain.features;
  managedUserSourcePresent =
    lib.any (row:
      row.configuration
      == "neko6"
      && row.scope == "home"
      && row.user == "tenzyu"
      && row.feature == "zsh"
      && row.enabled
      && lib.elem "modules/hosts/neko6/configuration.nix" row.sources.selection)
    domain.features;
  nativeOriginsPresent =
    domain.origins.nixos.neko5.system.jay.locations
    != []
    && domain.origins.nixos.neko5.home.tenzyu.jay.locations != [];
in {
  flake.featureInventory = domain;
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    browser = pkgs.writeShellApplication {
      name = "nixfiles-feature-browser";
      runtimeInputs = [pkgs.jq pkgs.fzf pkgs.ripgrep pkgs.bat pkgs.gitMinimal pkgs.coreutils];
      text = builtins.readFile ../../tools/operator/feature-browser.sh;
    };
    gc = pkgs.writeShellApplication {
      name = "nixfiles-store-gc";
      runtimeInputs = [pkgs.coreutils pkgs.less];
      text = builtins.readFile ../../lib/operator/store-policy.sh + "\n" + builtins.readFile ../../tools/operator/store-gc.sh;
    };
    lifecycleFixture = host:
      pkgs.writeTextFile {
        name = "nixos-system-${host}-26.11";
        destination = "/bin/switch-to-configuration";
        executable = true;
        text = "#!${pkgs.runtimeShell}\nexit 99\n";
      };
  in
    lib.mkIf (system == "x86_64-linux") {
      packages = {
        feature-browser = browser;
        store-gc = gc;
      };
      checks.operator-interface = assert lib.assertMsg (matches "system" && matches "home" && nativeOriginsPresent && managedUserSourcePresent)
      "Feature inventory lost the real Jay selection, registration or native origins";
        pkgs.runCommand "operator-interface" {nativeBuildInputs = [pkgs.nix pkgs.just pkgs.bash pkgs.coreutils pkgs.gitMinimal pkgs.jq pkgs.diffutils pkgs.gawk pkgs.gnused pkgs.util-linux (pkgs.python3.withPackages (ps: [ps.pyte])) config.packages.operator-rom];} ''
          export XDG_STATE_HOME="$TMPDIR/operator-state"
          test -x ${browser}/bin/nixfiles-feature-browser
          status=0
          ${gc}/bin/nixfiles-store-gc </dev/null || status=$?
          test "$status" = 2

          bash ${../../tools/operator/test-retain-neko5.sh} ${../../tools/operator/retain-neko5.sh}
          bash ${../../tools/operator/test-store-gc.sh} ${../../tools/operator/store-gc.sh}
          bash ${../../tools/operator/test-feature-browser.sh} ${../../tools/operator/feature-browser.sh}
          bash ${../../tools/operator}/test-remote-realise.sh ${../../tools/operator}/remote-realise.sh ${lifecycleFixture "neko5"} ${../../justfile} ${../../scripts/kernel/justfile}
          bash ${../../tools/operator}/test-os.sh ${../../tools/operator}/os.sh ${lifecycleFixture "fixture"}
          bash ${../../tools/operator}/test-phase.sh ${../../tools/operator}/phase.sh
          python3 ${../../tools/operator}/test-progress.py

          # Admission checks never contact the host daemon.
          source ${../../lib/operator/store-policy.sh}
          mkdir generation-a generation-b
          ln -s "$PWD/generation-a" current
          ln -s "$PWD/generation-a" booted
          ln -s "$PWD/generation-a" profile
          test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
          # Each independent mismatch or missing link must fail closed.
          for link in current booted profile; do
            ln -sfn "$PWD/generation-b" "$link"
            if consistent_generation current booted profile; then exit 1; fi
            rm "$link"
            if consistent_generation current booted profile; then exit 1; fi
            ln -s "$PWD/generation-a" "$link"
          done
          test "$(consistent_generation current booted profile)" = "$PWD/generation-a"
          touch "$out"
        '';
    };
}
