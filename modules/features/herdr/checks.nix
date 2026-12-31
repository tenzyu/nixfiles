{inputs, ...}: {
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: let
    herdr = inputs.llm-agents.packages.${system}.herdr;
    clipboard = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./test-clipboard.py ./integrations/herdr-wl-copy.sh];
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      herdr-clipboard =
        pkgs.runCommand "herdr-clipboard" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils];
        } ''
          export HOME="$TMPDIR"
          mkdir -p "$HOME"
          ${herdr}/bin/herdr --version | grep -Fx "herdr ${herdr.version}"
          test -s "${herdr}/share/zsh/site-functions/_herdr"
          test -s "${herdr}/share/skills/herdr/herdr/SKILL.md"
          test -d "${herdr}/share/herdr/integrations"
          export HERDR=${herdr}/bin/herdr
          python3 ${clipboard}/test-clipboard.py
          touch "$out"
        '';
    };
  };
}
