{
  flake.nixosModules.dsh =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.lists) singleton;
      inherit (lib.meta) getExe;
      inherit (lib.modules) mkIf;
      inherit (lib.options) mkOption;
      inherit (lib.types)
        bool
        int
        ints
        listOf
        package
        str
        ;

      cfg = config.services.dsh;
      nixStore = ".nix-store";
      stateDir = "/var/lib/dsh";
      envFile = "${stateDir}/.env";
      credentialsFile = "${stateDir}/.credentials.yaml";

      # Beside the other workspaces; their parent would contain them all.
      workspaces = "${stateDir}/workspace";
      defaultWorkspace = "${workspaces}/default";
    in
    {
      options.services.dsh = {
        enable = mkOption {
          type = bool;
          default = false;
          description = "Whether to run the DeepSeek Harness web UI.";
        };

        host = mkOption {
          type = str;
          default = "127.0.0.1";
          description = "Address the web UI binds to.";
        };

        port = mkOption {
          type = int;
          default = 8080;
          description = "Port the web UI binds to.";
        };

        publicUrl = mkOption {
          type = str;
          description = "Public URL the UI advertises.";
        };

        trustedHost = mkOption {
          type = str;
          description = "Host accepted in the Host header.";
        };

        apiKeyFile = mkOption {
          type = str;
          description = "File holding only the DeepSeek API key, readable by root alone. Keep it out of the state directory.";
        };

        package = mkOption {
          type = package;
          default = pkgs.deepseek-harness;
          description = "DeepSeek Harness package to run.";
        };

        tooling = mkOption {
          type = listOf package;
          default = singleton pkgs.bashInteractive;
          description = "Programs on the unit's PATH; bash is required by name.";
        };

        nixStoreCleanupDates = mkOption {
          type = str;
          default = "daily";
          description = "When to clean the workspace nix stores, as a systemd calendar event.";
        };

        nixStoreMaxSize = mkOption {
          type = ints.positive;
          default = 10;
          description = "Size in GiB above which a workspace's nix store is removed after collection.";
        };

        user = mkOption {
          type = str;
          default = "dsh";
          description = "User the service runs as.";
        };

        group = mkOption {
          type = str;
          default = "dsh";
          description = "Group the service runs as.";
        };
      };

      config = mkIf cfg.enable {
        systemd = {
          services.dsh = {
            description = "DeepSeek Harness web UI";

            wantedBy = singleton "multi-user.target";
            after = singleton "network-online.target";
            wants = singleton "network-online.target";

            # Everything the agent shells out to lives on the unit's PATH.
            path = cfg.tooling ++ [
              # dsh confines its commands with bwrap.
              pkgs.bubblewrap

              # nix as the service user, against a store in the workspace.
              (pkgs.writeShellApplication {
                name = "nix";
                runtimeInputs = singleton pkgs.nix;
                text = /* bash */ ''
                  export NIX_REMOTE="local?root=$PWD/${nixStore}"
                  exec nix "$@"
                '';
              })
            ];

            serviceConfig = {
              User = cfg.user;
              Group = cfg.group;
              WorkingDirectory = defaultWorkspace;
              StateDirectory = "dsh";
              StateDirectoryMode = "0750";

              # Sessions can read whatever the service user can. dsh keeps the
              # model key and its login secret in memory, so their files only
              # exist during startup. A new login secret signs browsers out.
              ExecStartPre = "+${
                getExe (
                  pkgs.writeShellApplication {
                    name = "dsh-write-secrets";
                    text = /* bash */ ''
                      rm -f ${credentialsFile}
                      { printf 'DEEPSEEK_API_KEY='; cat ${cfg.apiKeyFile}; } |
                        install -m 600 -o ${cfg.user} /dev/stdin ${envFile}
                    '';
                  }
                )
              }";
              ExecStart = "${getExe cfg.package} web --host ${cfg.host} --port ${toString cfg.port} --no-open --public-url ${cfg.publicUrl} --trusted-host ${cfg.trustedHost}";
              ExecStartPost = "+${
                getExe (
                  pkgs.writeShellApplication {
                    name = "dsh-remove-secrets";
                    runtimeInputs = singleton pkgs.systemd;
                    text = /* bash */ ''
                      trap 'rm -f ${envFile} ${credentialsFile}' EXIT
                      # dsh prints its login URL once every plugin has started.
                      until [[ $(journalctl -qo cat "_SYSTEMD_INVOCATION_ID=$INVOCATION_ID") == *token=* ]]; do
                        kill -0 "$MAINPID"
                        sleep 0.1
                      done
                    '';
                  }
                )
              }";

              Restart = "on-failure";
              RestartSec = 5;

              Environment = [
                "DSH_HOME=${stateDir}"
                "HOME=${stateDir}"
                "XDG_CACHE_HOME=/tmp/nix-cache"
              ];

              EnvironmentFile = "-${stateDir}/dsh.env";

              NoNewPrivileges = true;
              PrivateTmp = true;
              ProtectHome = true;
              ProtectSystem = "strict";
              ReadWritePaths = singleton stateDir;
              InaccessiblePaths = singleton "-/nix/var/nix/daemon-socket";
            };
          };

          # Collection runs outside the sandboxes, where it can see the paths
          # their processes hold. It reads session-owned stores, so it runs as the
          # service user; the size limit runs as root and holds even when a
          # session blocks collection.
          services.dsh-nix-store-cleanup = {
            description = "Clean DeepSeek Harness workspace nix stores";
            startAt = cfg.nixStoreCleanupDates;

            path = [
              pkgs.bash
              pkgs.nix
              pkgs.util-linux
            ];

            script = /* bash */ ''
              setpriv --reuid ${cfg.user} --regid ${cfg.group} --clear-groups \
                find ${stateDir} -type d -name ${nixStore} -prune \
                -exec timeout --kill-after 10s 5m nix-store --gc --store 'local?root={}' \; || true

              find ${stateDir} -type d -name ${nixStore} -prune -execdir bash -c '
                size=$(du -sm "$1" | cut -f1)
                if ((size > ${toString (cfg.nixStoreMaxSize * 1024)})); then
                  echo "removing $PWD/$1: $size MiB"
                  rm -rf "$1"
                fi
              ' _ {} \;
            '';

            serviceConfig = {
              Type = "oneshot";

              CapabilityBoundingSet = [
                "CAP_DAC_OVERRIDE"
                "CAP_SETGID"
                "CAP_SETUID"
              ];
              NoNewPrivileges = true;
              PrivateTmp = true;
              ProtectHome = true;
              ProtectSystem = "strict";
              ReadWritePaths = singleton stateDir;
            };
          };

          timers.dsh-nix-store-cleanup.timerConfig.Persistent = true;

          tmpfiles.rules = map (path: "d ${path} 0750 ${cfg.user} ${cfg.group} -") [
            workspaces
            defaultWorkspace
          ];
        };

        users.groups.${cfg.group} = { };

        users.users.${cfg.user} = {
          isSystemUser = true;
          inherit (cfg) group;
          home = stateDir;
          createHome = true;
          shell = pkgs.bash;
        };

        environment.systemPackages = singleton cfg.package;

        networking.firewall.allowedTCPPorts = singleton cfg.port;
      };
    };
}
