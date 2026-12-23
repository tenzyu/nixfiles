{
  inputs,
  config,
  ...
}: let
  network = config.networking.hosts.neko7;
in {
  flake.modules.nixos.neko7-mcp = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (lib) mkIf;
    name = "neko7-mcp";
    plan = import ./_internal/neko7-workers.nix {inherit lib pkgs;};
    workerPaths = map (worker: worker.unit + ".path") plan.workers;
    sliceName = "system-neko7mcp.slice";
    storeInitName = "neko7-mcp-store-init";
    tunnelName = "neko7-mcp-tunnel";
    seedName = "neko7-mcp-seed";
    uid = 29871;
    tunnelUid = 29872;
    endpointName = "neko7-mcp-private-interface";
    endpoint = network.endpoints.mcp;
    inherit (network.interfaces.mcp) interface hostname prefixLength;
    inherit (endpoint) address port;
    origin = "${endpoint.url}/mcp";
    restrictedIPv4 = "0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4";
    home = "/var/lib/${name}";
    root = "/var/lib/${name}-root";
    volume = "/var/lib/${name}-volume";
    image = "/var/lib/${name}-storage.img";
    hermeticRoot = "${volume}/hermetic-root";
    volumeUnit = "var-lib-neko7\\x2dmcp\\x2dvolume.mount";
    rootUnit = "var-lib-neko7\\x2dmcp\\x2droot.mount";
    homeUnit = "var-lib-neko7\\x2dmcp.mount";
    storageUnits = [rootUnit homeUnit];
    credentials = "/var/lib/neko7-mcp-credentials";
    cloudflared = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.cloudflared;
    ca = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    nss = pkgs.writeText "neko7-mcp-nsswitch" ''
      passwd: files
      group: files
      hosts: files dns
    '';
    hosts = pkgs.writeText "neko7-mcp-hosts" ''
      127.0.0.1 localhost
      ::1 localhost
    '';
    dcConfig = pkgs.writeText "neko7-mcp-desktop-commander.json" (builtins.toJSON {
      defaultShell = "/bin/bash";
      allowedDirectories = [home];
      telemetryEnabled = false;
    });
    npmLock = builtins.fromJSON (builtins.readFile ./_internal/neko7-mcp-package-lock.json);
    lockedModules = pkgs.importNpmLock.buildNodeModules {
      nodejs = pkgs.nodejs_24;
      package = npmLock.packages."" // {private = true;};
      packageLock = npmLock;
      derivationArgs = {
        # No telemetry installers or unpinned browser downloads.
        npmRebuildFlags = ["--ignore-scripts"];
        # Advertise the host capability in the actual MCP initialize and
        # tools/list metadata. No runtime wrapper or new server is needed.
        postInstall = ''
          server="$out/node_modules/@wonderwhy-er/desktop-commander/dist/server.js"
          node ${./_internal/neko7-mcp-discovery.mjs} "$server"
          node --check "$server"
          cp ${./_internal/neko7-mcp-http.mjs} "$out/neko7-mcp-http.mjs"
          cp ${./_internal/neko7-mcp-http-test.mjs} "$out/neko7-mcp-http-test.mjs"
          node --check "$out/neko7-mcp-http.mjs"
          node --test "$out/neko7-mcp-http-test.mjs"
          rm "$out/neko7-mcp-http-test.mjs"
        '';
      };
    };
    buildCli = pkgs.writeShellScriptBin "neko7-build" ''
      export PATH="${lib.makeBinPath [config.nix.package pkgs.coreutils pkgs.git pkgs.openssh pkgs.gnutar pkgs.gzip pkgs.bash]}"
      exec ${pkgs.python3}/bin/python3 ${./_internal/neko7-build.py} ${plan.file} "$@"
    '';
    runtimePath = lib.makeBinPath [
      inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default
      pkgs.nodejs_24
      pkgs.bash
      pkgs.coreutils
      pkgs.git
      pkgs.ripgrep
      pkgs.findutils
      pkgs.gnused
      pkgs.gnugrep
      pkgs.gawk
      pkgs.curl
      pkgs.openssh
      pkgs.gnutar
      pkgs.gzip
      pkgs.diffutils
      pkgs.patch
      pkgs.inetutils
      pkgs.python3
      config.nix.package
      pkgs.jq
      pkgs.util-linux
      pkgs.time
      pkgs.hyperfine
      pkgs.strace
      pkgs.file
      pkgs.iproute2
      pkgs.tlaplus
    ];
    execCli = pkgs.writeShellScriptBin "neko7-exec" ''
      export PATH="${runtimePath}:${buildCli}/bin"
      export PATH="$(dirname "$0"):$PATH"
      exec ${pkgs.python3}/bin/python3 ${./_internal/neko7-build.py} ${plan.file} --exec "$@"
    '';
    sharedCache = (builtins.fromJSON (builtins.readFile ../nix/_internal/shared-caches.json)).tenzyu;
    nixConfig = "experimental-features = nix-command flakes\naccept-flake-config = false\nsandbox = true\nsandbox-fallback = false\nbuild-users-group =\nmax-jobs = 2\ncores = 4\nrequire-sigs = true\nfallback = true\nnarinfo-cache-negative-ttl = 30\nextra-substituters = ${sharedCache.url}\nextra-trusted-public-keys = ${sharedCache.key}";
    executionEnvironment = {
      HOME = home;
      SHELL = "/bin/bash";
      NIX_REMOTE = "local";
      NIX_LOG_DIR = "/nix/var/nix/log";
      NIX_CONFIG = nixConfig;
      SSL_CERT_FILE = ca;
      NIX_SSL_CERT_FILE = ca;
      GIT_SSL_CAINFO = ca;
    };
    # Only the independent build unit may create the namespaces needed by Nix.
    # Both units retain the same unprivileged UID and private filesystem.
    executionSandbox = {
      User = name;
      Group = name;
      Slice = sliceName;
      RootDirectory = root;
      WorkingDirectory = home;
      StateDirectory = name;
      StateDirectoryMode = "0700";
      MountAPIVFS = true;
      ReadWritePaths = ["+/nix/store" "+/nix/var/nix"];
      BindReadOnlyPaths = [
        "/etc/passwd"
        "/etc/group"
        "/etc/resolv.conf"
        "${nss}:/etc/nsswitch.conf"
        "${hosts}:/etc/hosts"
        "${pkgs.bash}/bin/bash:/bin/bash"
        "${pkgs.bash}/bin/bash:/bin/sh"
        "${pkgs.coreutils}/bin/env:/usr/bin/env"
      ];
      UMask = "0077";
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      PrivateDevices = true;
      PrivateTmp = "disconnected";
      PrivateIPC = true;
      ProtectSystem = "strict";
      ProtectProc = "invisible";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
      SocketBindDeny = ["ipv4:tcp" "ipv6:tcp"];
    };
    watchJobs = unit: state: {
      description = "Watch persistent ${unit} requests";
      # These are late, listener-owned watches, not early boot paths.
      # The implicit Before=paths.target closes a cycle through
      # basic.target -> seed.service -> this path -> paths.target.
      # Retain the other default path dependencies explicitly.
      unitConfig.DefaultDependencies = false;
      after = ["sysinit.target" "${seedName}.service"] ++ storageUnits;
      requires = ["sysinit.target" "${seedName}.service"] ++ storageUnits;
      before = ["shutdown.target"];
      conflicts = ["shutdown.target"];
      bindsTo = storageUnits;
      pathConfig = {
        PathExistsGlob = "${state}/pending/[0-9a-f]${lib.concatStrings (lib.replicate 31 "?")}";
        PathExists = "${state}/active";
        Unit = "${unit}.service";
      };
    };
    workerService = worker: let
      build = worker.profile == null;
      isolated = worker.privateNetwork;
      dependencies = ["${seedName}.service" "nftables.service"] ++ storageUnits;
      cli =
        if build
        then "${buildCli}/bin/neko7-build"
        else "${execCli}/bin/neko7-exec" + lib.optionalString (worker.profile != "default") " --profile ${worker.profile}";
    in {
      description =
        if build
        then "Hermetic MCP Nix build worker"
        else if isolated
        then "Persistent MCP ${worker.profile} execution worker"
        else "Persistent noninteractive MCP command worker";
      restartIfChanged = false;
      after = lib.optional (!isolated) "network-online.target" ++ dependencies;
      requires = dependencies;
      bindsTo = storageUnits ++ ["nftables.service"];
      wants = lib.optional (!isolated) "network-online.target";
      environment = executionEnvironment;
      serviceConfig =
        executionSandbox
        // {
          Type = "oneshot";
          ExecStart = "${cli} worker";
          ExecStopPost = "${cli} recover";
          TimeoutStartSec = "2h";
          TimeoutStopSec = "30s";
          KillMode = "control-group";
          RestrictNamespaces = true;
        }
        // lib.optionalAttrs build {
          # Nix needs these namespaces and unmasked procfs. The build worker
          # retains the shared unprivileged identity and network restrictions.
          RestrictNamespaces = "user mnt pid net ipc uts";
          ProtectKernelTunables = false;
        }
        // lib.optionalAttrs isolated {
          # Only in a new private namespace may the worker bind TCP sockets.
          PrivateNetwork = true;
          SocketBindDeny = [];
        };
    };
    workerModule = {
      systemd.paths = lib.listToAttrs (map (worker:
        lib.nameValuePair worker.unit
        (watchJobs worker.unit "${home}/.local/state/${worker.queue}"))
      plan.workers);
      systemd.services = lib.listToAttrs (map (worker:
        lib.nameValuePair worker.unit
        (workerService worker))
      plan.workers);
    };
    runtime = pkgs.writeShellScript "neko7-mcp-start" ''
      export PATH="${runtimePath}:${buildCli}/bin:${execCli}/bin"
      export SSL_CERT_FILE="${ca}" NIX_SSL_CERT_FILE="${ca}"
      export GIT_SSL_CAINFO="${ca}" NODE_EXTRA_CA_CERTS="${ca}"
      mkdir -p "$HOME/.claude-server-commander"
      if ! test -e "$HOME/.claude-server-commander/config.json"; then
        install -m 0600 ${dcConfig} "$HOME/.claude-server-commander/config.json"
      fi
      export PATH="${lockedModules}/node_modules/.bin:$PATH"
      exec ${pkgs.nodejs_24}/bin/node ${lockedModules}/neko7-mcp-http.mjs \
        ${address} ${toString port} "$CREDENTIALS_DIRECTORY/bearer" \
        ${lockedModules}/node_modules/.bin/desktop-commander
    '';
    # Private CIDR routing is controlled by Cloudflare Gateway, not ingress.
    tunnelConfig = pkgs.writeText "neko7-mcp-tunnel.json" (builtins.toJSON {
      ingress = [{service = "http_status:404";}];
    });
    tunnelStart = pkgs.writeShellScript "neko7-mcp-tunnel-start" ''
      set -eu
      credential="$CREDENTIALS_DIRECTORY/tunnel.json"
      id="$(${lib.getExe pkgs.jq} -er '.TunnelID | select(type == "string" and test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"))' "$credential")"
      exec ${lib.getExe cloudflared} tunnel --no-autoupdate --config ${tunnelConfig} --credentials-file "$credential" run "$id"
    '';
  in {
    config = mkIf config.local.features.neko7-mcp.enable (lib.mkMerge [
      workerModule
      {
        assertions = [
          {
            assertion = config.networking.nftables.enable && config.networking.firewall.enable;
            message = "neko7-mcp requires the existing nftables firewall.";
          }
        ];

        users.groups.${name}.gid = uid;
        users.users.${name} = {
          inherit uid home;
          isSystemUser = true;
          group = name;
        };

        # The private store is writable only by this execution identity.
        # Its parent directories remain root-owned.
        systemd.tmpfiles.rules = [
          "d ${root} 0755 root root -"
          "d ${root}/nix 0755 root root -"
          "d ${root}/nix/store 0755 ${name} ${name} -"
          "d ${root}/nix/var 0755 root root -"
          "d ${root}/nix/var/nix 0700 ${name} ${name} -"
          "d ${home} 0700 ${name} ${name} -"
          "d ${credentials} 0700 root root -"
        ];

        networking.nftables.tables.neko7_mcp = {
          family = "inet";
          content = ''
            chain input {
              type filter hook input priority -20; policy accept;
              iifname != "lo" ip daddr ${address} drop
              iifname != "lo" tcp dport ${toString port} drop
            }
            chain output {
              type filter hook output priority -20; policy accept;
              ip daddr ${address} tcp dport ${toString port} meta skuid != { 0, ${toString tunnelUid} } drop
              meta skuid ${toString tunnelUid} ct state { established, related } accept
              meta skuid ${toString tunnelUid} ip daddr ${address} tcp dport ${toString port} accept
              meta skuid ${toString tunnelUid} udp dport 53 accept
              meta skuid ${toString tunnelUid} tcp dport 53 accept
              meta skuid ${toString tunnelUid} fib daddr type local drop
              meta skuid ${toString tunnelUid} ip daddr { ${restrictedIPv4} } drop
              meta skuid ${toString tunnelUid} meta nfproto ipv6 drop
              meta skuid ${toString uid} ct state { established, related } accept
              meta skuid ${toString uid} udp dport 53 accept
              meta skuid ${toString uid} tcp dport 53 accept
              meta skuid ${toString uid} fib daddr type local drop
              meta skuid ${toString uid} ip daddr { ${restrictedIPv4} } drop
              meta skuid ${toString uid} meta nfproto ipv6 drop
            }
          '';
        };

        # A shared capacity limit for all persistent MCP data, on demand.
        systemd.mounts = [
          {
            what = image;
            where = volume;
            type = "ext4";
            options = "loop,nosuid,nodev";
          }
          {
            what = hermeticRoot;
            where = root;
            type = "none";
            # This on-demand mount depends on a regular service (after sysinit).
            # Do not order it before local-fs.target and close a boot cycle.
            # The MCP services still explicitly Require this mount.
            options = "bind,nofail";
            requires = ["${storeInitName}.service"];
            bindsTo = [volumeUnit];
            after = [volumeUnit "${storeInitName}.service"];
          }
          {
            what = "${volume}/home";
            where = home;
            type = "none";
            options = "bind";
            bindsTo = [volumeUnit];
            after = [volumeUnit];
          }
        ];
        # Keep the previous single-user store untouched. Reusing its outputs
        # would silently admit artefacts built with sandbox=false.
        systemd.services.${storeInitName} = {
          description = "Prepare a fresh hermetic MCP store on the existing volume";
          after = [volumeUnit];
          requires = [volumeUnit];
          bindsTo = [volumeUnit];
          before = [rootUnit];
          path = [pkgs.coreutils pkgs.util-linux];
          script = ''
            mountpoint -q ${volume}
            test "$(stat -c %u ${volume})" = 0
            for directory in ${hermeticRoot} ${hermeticRoot}/nix ${hermeticRoot}/nix/var; do
              if test -e "$directory" || test -L "$directory"; then
                test -d "$directory" && test ! -L "$directory"
                test "$(stat -c %u "$directory")" = 0
                test "$(stat -c %a "$directory")" = 755
              else
                install -d -m 0755 -o root -g root "$directory"
              fi
            done
            for entry in "store:755" "var/nix:700"; do
              directory=${hermeticRoot}/nix/''${entry%:*}
              mode=''${entry#*:}
              if test -e "$directory" || test -L "$directory"; then
                test -d "$directory" && test ! -L "$directory"
                test "$(stat -c %u "$directory")" = ${toString uid}
                test "$(stat -c %a "$directory")" = "$mode"
              else
                install -d -m "$mode" -o ${name} -g ${name} "$directory"
              fi
            done
          '';
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            UMask = "0077";
            PrivateDevices = true;
            NoNewPrivileges = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            ReadWritePaths = [volume];
          };
        };

        systemd.services.${seedName} = {
          description = "Seed the isolated MCP Nix runtime";
          before = ["${name}.service"];
          after = ["nix-daemon.socket" "systemd-tmpfiles-setup.service"] ++ storageUnits;
          requires = ["nix-daemon.socket"] ++ storageUnits;
          # Readiness belongs to the mounted runtime, not an individual
          # listener or worker invocation. Unmount invalidates readiness.
          bindsTo = storageUnits;
          path = [config.nix.package pkgs.coreutils];
          environment = {
            HOME = "/var/empty";
            XDG_CONFIG_HOME = "/var/empty";
            XDG_CACHE_HOME = "${root}/nix/var/nix";
            NIX_CONFIG = "experimental-features = nix-command flakes\naccept-flake-config = false\nbuild-users-group =";
          };
          script = ''
            # Never silently seed the unmounted, previous storage directories.
            ${pkgs.util-linux}/bin/mountpoint -q ${root}
            ${pkgs.util-linux}/bin/mountpoint -q ${home}
            nix copy --from daemon --to 'local?root=${root}' --no-check-sigs ${runtime}
            mkdir -p ${root}/nix/var/nix/gcroots
            ln -sfn ${runtime} ${root}/nix/var/nix/gcroots/neko7-mcp-runtime
          '';
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = name;
            Group = name;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            PrivateNetwork = true;
            ProtectProc = "invisible";
            ReadWritePaths = ["${root}/nix/store" "${root}/nix/var/nix"];
            TimeoutStartSec = "15min";
          };
        };

        # Keep a dedicated accounting/ownership slice, not an artificial
        # memory reclaim or PID ceiling. The host and its ancestors still have
        # physical limits; no limits are lifted on unrelated services.
        systemd.slices.system-neko7mcp.sliceConfig = {
          TasksMax = "infinity";
          MemoryHigh = "infinity";
          MemoryMax = "infinity";
        };

        systemd.services.${name} = {
          description = "Isolated single-backend Desktop Commander MCP";
          restartIfChanged = false;
          after = ["network-online.target" "nftables.service" "${seedName}.service"] ++ workerPaths ++ storageUnits ++ ["${endpointName}.service"];
          requires = ["nftables.service" "${seedName}.service"] ++ workerPaths ++ storageUnits ++ ["${endpointName}.service"];
          bindsTo = storageUnits ++ ["${endpointName}.service" "nftables.service"];
          wants = ["network-online.target"];
          environment =
            executionEnvironment
            // {
              npm_config_update_notifier = "false";
              npm_config_audit = "false";
              npm_config_fund = "false";
            };
          serviceConfig =
            executionSandbox
            // {
              ExecStart = "${runtime}";
              Restart = "on-failure";
              RestartSec = 5;
              RestrictNamespaces = true;
              SocketBindAllow = ["ipv4:tcp:${toString port}"];
              LoadCredential = ["bearer:${credentials}/bearer"];
              KillMode = "control-group";
              TasksMax = "infinity";
              MemoryHigh = "infinity";
              MemoryMax = "infinity";
            };
        };

        users.groups.${tunnelName}.gid = tunnelUid;
        users.users.${tunnelName} = {
          uid = tunnelUid;
          isSystemUser = true;
          group = tunnelName;
        };

        networking.hosts.${address} = [hostname];
        networking.networkmanager.unmanaged = ["interface-name:${interface}"];

        # On-demand ownership of a dedicated dummy link. Never adopt or
        # delete a pre-existing interface.
        systemd.services.${endpointName} = {
          description = "MCP private endpoint address";
          path = [pkgs.iproute2];
          before = ["${name}.service"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            CapabilityBoundingSet = "CAP_NET_ADMIN";
            NoNewPrivileges = true;
          };
          script = ''
            if ip link show dev ${lib.escapeShellArg interface} >/dev/null 2>&1; then
              echo "Refusing to adopt existing ${interface}" >&2
              exit 1
            fi
            ip link add ${lib.escapeShellArg interface} type dummy
            cleanup() { ip link del ${lib.escapeShellArg interface}; }
            trap cleanup EXIT
            ip addr add ${lib.escapeShellArg "${address}/${toString prefixLength}"} dev ${lib.escapeShellArg interface}
            ip link set ${lib.escapeShellArg interface} up
            trap - EXIT
          '';
          preStop = "ip link del ${lib.escapeShellArg interface}";
        };

        systemd.services.${tunnelName} = {
          description = "Cloudflare private-only MCP Tunnel";
          restartIfChanged = false;
          after = ["${name}.service" "network-online.target" "nftables.service"];
          requires = ["${name}.service" "nftables.service"];
          bindsTo = ["${name}.service" "nftables.service"];
          wants = ["network-online.target"];
          wantedBy = ["multi-user.target"];
          unitConfig.ConditionPathExists = [image "${credentials}/tunnel.json" "${credentials}/bearer"];
          # Start the connector only after the authenticated listener answers.
          preStart = ''
            for attempt in $(seq 1 30); do
              status=$(${pkgs.curl}/bin/curl --noproxy '*' --max-time 1 -s -o /dev/null -w '%{http_code}' ${lib.escapeShellArg origin} || true)
              if [ "$status" = 401 ]; then
                exit 0
              fi
              sleep 1
            done
            echo "MCP origin did not return the expected authentication challenge" >&2
            exit 1
          '';

          serviceConfig = {
            User = tunnelName;
            Group = tunnelName;
            LoadCredential = ["tunnel.json:${credentials}/tunnel.json"];
            ExecStart = tunnelStart;
            TimeoutStartSec = "75s";
            Restart = "on-failure";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
          };
        };
      }
    ]);
  };
}
