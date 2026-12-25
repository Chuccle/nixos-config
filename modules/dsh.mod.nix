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
        listOf
        package
        str
        ;

      cfg = config.services.dsh;
      nixStore = ".nix-store";
      stateDir = "/var/lib/dsh";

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

              ExecStart = "${getExe cfg.package} web --host ${cfg.host} --port ${toString cfg.port} --no-open --public-url ${cfg.publicUrl} --trusted-host ${cfg.trustedHost}";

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
