{self, ...}: {
  flake.wrappers.tofi = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: {
    imports = [wlib.wrapperModules.tofi];

    settings = {
      font = "FiraCode Nerd Font";
      font-size = 11;
      background-color = "#1e1e2eff";
      text-color = "#cdd6f4ff";
      selection-color = "#89b4faff";
      fuzzy-match = true;
      require-match = true;
    };
    envDefault.FONTCONFIG_FILE = pkgs.writeText "tofi-fonts.conf" ''
      <fontconfig>
        <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
        <dir>${pkgs.nerd-fonts.fira-code}/share/fonts</dir>
        <cachedir prefix="xdg">fontconfig</cachedir>
      </fontconfig>
    '';

    argv0 = "tofi";
    wrapperVariants = {
      tofi-run.argv0 = "tofi-run";
      tofi-drun.argv0 = "tofi-drun";
    };
    # Tofi loads every --config argument, so only pass the default when none is supplied.
    flags."--config" = lib.mkForce null;
    runShell = [
      ''
        skip_value=
        config_supplied=
        for arg; do
          if [[ $skip_value ]]; then
            skip_value=
            continue
          fi
          case "''${arg%%=*}" in
            --) break ;;
            -c*|--con|--conf|--confi|--config)
              config_supplied=1
              break
              ;;
            --*)
              if [[ $arg != *=* && --help != "$arg"* && --late-keyboard-init != "$arg"* ]]; then
                skip_value=1
              fi
              ;;
          esac
        done
        if [[ ! $config_supplied ]]; then
          set -- --config ${lib.escapeShellArg config.constructFiles.generatedConfig.path} "$@"
        fi
      ''
    ];
  };

  perSystem = {
    config,
    lib,
    pkgs,
    ...
  }: let
    available = lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.tofi;
    # Tofi diagnoses unknown options and continues to Wayland. Distinct
    # invalid keys reveal which files it parsed, including double loading.
    probe = self.wrappers.tofi.wrap {
      inherit pkgs;
      settings.invalid-default = true;
    };
  in {
    wrappers.packages.tofi = !available;
    checks = lib.mkIf available {
      tofi =
        pkgs.runCommand "tofi-config" {
          nativeBuildInputs = [config.packages.tofi];
        } ''
          export HOME="$TMPDIR/home"
          export XDG_CONFIG_HOME="$HOME/.config"
          export XDG_RUNTIME_DIR="$TMPDIR/runtime" WAYLAND_DISPLAY=tofi-test-missing
          unset WAYLAND_SOCKET
          mkdir -m 555 "$HOME"
          mkdir -m 700 "$XDG_RUNTIME_DIR"

          run_tofi() {
            local status=0
            "$@" </dev/null 2>stderr || status=$?
            test "$status" -eq 1
          }

          # Use the native client's missing-display failure as a control
          # for extra diagnostics from the generated configuration.
          touch empty
          run_tofi ${pkgs.tofi}/bin/tofi -c "$PWD/empty"
          mv stderr baseline
          for launcher in tofi tofi-run tofi-drun; do
            run_tofi "$launcher" --prompt-text --config --font-size=19
            diff -u baseline stderr
            run_tofi "${probe}/bin/$launcher" --prompt-text --config --font-size=19
            grep -q invalid-default stderr
          done

          custom="$TMPDIR/custom config"
          printf '%s\n' 'invalid-custom = yes' > "$custom"
          check_custom_config() {
            run_tofi ${probe}/bin/tofi "$@"
            grep -q invalid-custom stderr
            if grep -q invalid-default stderr; then exit 1; fi
          }
          check_custom_config --config "$custom"
          check_custom_config "--config=$custom"
          check_custom_config -c "$custom"
          check_custom_config "-c$custom"
          check_custom_config --conf "$custom"

          test -z "$(ls -A "$HOME")"
          touch "$out"
        '';
    };
  };

  flake.modules.user.tofi = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.tofi.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.tofi];
    };
  };
}
