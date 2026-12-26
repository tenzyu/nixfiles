{
  configurations.nixos.neko5.module = {
    local.users.tenzyu.homeModule.imports = [
      ({
        lib,
        pkgs,
        ...
      }: {
        # The packaged unit uses /usr/bin and the script uses fixed /tmp names.
        systemd.user = {
          services.neko5-module-history = {
            Unit.Description = "Record loaded kernel modules for the next profile review";
            Service = {
              Type = "oneshot";
              PrivateTmp = true;
              UMask = "0077";
              Environment = "PATH=${lib.makeBinPath (with pkgs; [coreutils getent gnugrep gnused gawk])}";
              ExecStart = "${lib.getExe pkgs.modprobed-db} storesilent";
            };
          };
          timers.neko5-module-history = {
            Unit.Description = "Sample module use during desktop sessions";
            Timer = {
              OnStartupSec = "1min";
              OnUnitActiveSec = "15min";
            };
            Install.WantedBy = ["timers.target"];
          };
        };

        # Install the config files normally. Apply reloads at the next app launch,
        # outside Home Manager activation and its protected HOME write checks.
        xdg.configFile = lib.genAttrs [
          "mako/config"
          "waybar/config"
          "waybar/style.css"
        ] (_: {onChange = lib.mkForce "";});
      })
    ];

    # Retain inactive Catppuccin/Waybar generated files as disabled entries.
    # This is separate from the user's explicit Waybar feature selection.
    local.users.tenzyu.homeModule.xdg.configFile = {
      "waybar/config".enable = false;
      "waybar/style.css".enable = false;
    };
  };
}
