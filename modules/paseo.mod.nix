{ self, ... }:
{
  flake.nixosModules.paseo =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.lists) map singleton;
      inherit (lib.meta) getExe;
      inherit (lib.modules) mkIf;
      inherit (lib.options) mkOption;
      inherit (lib.strings) escapeShellArg toJSON;
      inherit (lib.types)
        bool
        listOf
        package
        port
        str
        ;

      cfg = config.services.paseo;
      openshell = config.services.openshell.package;

      home = "/sandbox/home";
      model = "deepseek-flash";
      provider = "deepseek";

      https = host: {
        inherit host;
        port = 443;
      };

      # A rule matches the real path of the program that connects
      anyBinary = "/nix/store/**";

      codexConfig = (pkgs.formats.toml { }).generate "codex-config.toml" {
        inherit model;
        model_provider = provider;
        model_context_window = 1048576;
        web_search = "disabled";

        # Codex's own sandbox cannot start inside OpenShell, which confines it instead
        sandbox_mode = "danger-full-access";

        model_providers.${provider} = {
          name = "DeepSeek";
          base_url = "https://api.deepseek.com";
          env_key = "DEEPSEEK_API_KEY";
          wire_api = "responses";
        };
      };

      paseoConfig = pkgs.writers.writeJSON "paseo-config.json" {
        version = 1;

        daemon = {
          listen = "127.0.0.1:${toString cfg.port}";
          inherit (cfg) hostnames;
          relay.enabled = false;
        };

        features = {
          webUi.enabled = true;
          dictation.enabled = false;
          voiceMode.enabled = false;
        };

        agents.providers.codex.models = singleton {
          id = model;
          label = "DeepSeek Flash";
          isDefault = true;
        };
      };

      # Settings changed in the UI stay, except the ones set here
      entrypoint = pkgs.writeShellApplication {
        name = "paseo-sandbox";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.paseo
        ];
        text = /* bash */ ''
          umask 077
          export HOME=${home}
          mkdir -p ~/.paseo ~/workspace

          [ -s ~/.paseo/config.json ] || echo '{}' >~/.paseo/config.json
          jq --slurp '.[0] * .[1] * { daemon: { auth: { password: env.PASEO_PASSWORD_HASH } } }' \
            ~/.paseo/config.json ${paseoConfig} >~/.paseo/config.json.new
          mv ~/.paseo/config.json.new ~/.paseo/config.json

          cd ~/workspace
          exec paseo daemon run
        '';
      };

      image = pkgs.dockerTools.streamLayeredImage {
        name = "paseo-sandbox";

        contents = [
          pkgs.cacert
          pkgs.codex
          pkgs.dockerTools.binSh
          pkgs.dockerTools.usrBinEnv
          pkgs.paseo
          entrypoint
        ]
        ++ cfg.tooling;

        fakeRootCommands = /* bash */ ''
          mkdir -p etc/codex sandbox/home tmp
          cp ${codexConfig} etc/codex/config.toml
          echo 'sandbox:x:1000:1000::/sandbox:/bin/bash' >etc/passwd
          echo 'sandbox:x:1000:' >etc/group
          chown -R 1000:1000 sandbox
          chmod 1777 tmp
        '';

        config = {
          Cmd = singleton "/bin/sh";
          Env = singleton "PATH=/bin";
          Labels.${imageLabel} = "";
          User = "1000:1000";
          WorkingDir = "/sandbox";
        };
      };

      imageLabel = "paseo-sandbox";
      imageRef = "${image.imageName}:${image.imageTag}";

      # The sandbox holds a placeholder; OpenShell swaps in the key on the way out
      providerProfile = pkgs.writers.writeJSON "openshell-deepseek.json" {
        id = provider;
        display_name = "DeepSeek";
        category = "inference";
        inference_capable = true;

        credentials = singleton {
          name = "api_key";
          env_vars = singleton "DEEPSEEK_API_KEY";
          required = true;
          auth_style = "bearer";
          header_name = "authorization";
        };

        endpoints = singleton (
          https "api.deepseek.com"
          // {
            protocol = "rest";
            access = "read-write";
            enforcement = "enforce";
          }
        );

        binaries = singleton anyBinary;
      };

      policy = pkgs.writers.writeJSON "openshell-policy.json" {
        version = 1;

        filesystem_policy = {
          include_workdir = true;
          read_only = [
            "/bin"
            "/dev/urandom"
            "/etc"
            "/lib"
            "/nix/store"
            "/proc"
            "/usr"
          ];
          read_write = [
            "/dev/null"
            "/dev/ptmx"
            "/dev/pts"
            "/dev/tty"
            "/sandbox"
            "/tmp"
          ];
        };

        landlock.compatibility = "hard_requirement";

        network_policies.allowed_hosts = {
          endpoints =
            cfg.allowedHosts
            |> map (
              host:
              https host
              // {
                protocol = "rest";
                access = "full";
                enforcement = "enforce";

                # npm asks for scoped packages as @scope%2fname
                allow_encoded_slash = true;
              }
            );
          binaries = singleton { path = anyBinary; };
        };
      };

      # Without these the units are skipped rather than failing
      secretFiles = [
        cfg.apiKeyFile
        cfg.passwordHashFile
      ];

      driverConfig = toJSON {
        docker.mounts = singleton {
          type = "volume";
          source = "paseo";
          target = home;
          read_only = false;
        };
      };
    in
    {
      imports = singleton self.nixosModules.openshell;

      options.services.paseo = {
        enable = mkOption {
          type = bool;
          default = false;
          description = "Whether to run Paseo and Codex, on DeepSeek, inside one OpenShell sandbox.";
        };

        port = mkOption {
          type = port;
          default = 6767;
          description = "Port the web UI is served on, on every interface.";
        };

        hostnames = mkOption {
          type = listOf str;
          default = [ ];
          description = "Names accepted in the Host header, besides IP addresses and localhost.";
        };

        apiKeyFile = mkOption {
          type = str;
          description = "File holding the DeepSeek API key. Sessions cannot read the key.";
        };

        passwordHashFile = mkOption {
          type = str;
          description = "File holding the bcrypt hash of the web UI password. Sessions can read the hash.";
        };

        allowedHosts = mkOption {
          type = listOf str;
          default = [ ];
          description = "Hosts sessions may reach over HTTPS, besides DeepSeek's API.";
        };

        tooling = mkOption {
          type = listOf package;
          default = [ ];
          description = "Programs on the PATH of sessions.";
        };
      };

      config = mkIf cfg.enable {
        services.openshell = {
          enable = true;
          settings.openshell.drivers.docker.allow_driver_config = true;
        };

        # The sandbox is rebuilt on every start; ${home} lives in a volume
        systemd.services.paseo = {
          description = "Paseo and Codex in an OpenShell sandbox";

          wantedBy = singleton "multi-user.target";
          after = singleton "openshell-gateway.service";
          wants = singleton "openshell-gateway.service";

          unitConfig.ConditionPathExists = secretFiles;

          environment.HOME = "/root";

          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;

            LoadCredential = [
              "api-key:${cfg.apiKeyFile}"
              "password-hash:${cfg.passwordHashFile}"
            ];

            ExecStart =
              getExe
              <| pkgs.writeShellApplication {
                name = "paseo-start";
                runtimeInputs = [
                  config.virtualisation.docker.package
                  openshell
                ];
                text = /* bash */ ''
                  DEEPSEEK_API_KEY=$(<"$CREDENTIALS_DIRECTORY/api-key")
                  PASEO_PASSWORD_HASH=$(<"$CREDENTIALS_DIRECTORY/password-hash")
                  export DEEPSEEK_API_KEY PASEO_PASSWORD_HASH

                  docker image inspect ${imageRef} >/dev/null 2>&1 || ${image} | docker load
                  docker volume create \
                    --label openshell.ai/sandbox-attachable=true \
                    --label openshell.ai/sandbox-attachable-workspace=default \
                    paseo

                  openshell sandbox delete paseo
                  openshell provider delete ${provider}
                  openshell provider profile delete ${provider}

                  openshell provider profile import --file ${providerProfile}
                  openshell provider create \
                    --name ${provider} \
                    --type ${provider} \
                    --credential DEEPSEEK_API_KEY

                  openshell sandbox create \
                    --name paseo \
                    --from ${imageRef} \
                    --provider ${provider} \
                    --policy ${policy} \
                    --driver-config-json ${escapeShellArg driverConfig} \
                    --env-from PASEO_PASSWORD_HASH \
                    --restart-policy always \
                    --detach \
                    --no-tty \
                    -- ${getExe entrypoint}

                  docker image prune --all --force --filter label=${imageLabel}
                '';
              };
            ExecStop = "${getExe openshell} sandbox delete paseo";

            Restart = "on-failure";
            RestartSec = 10;
            TimeoutStartSec = "15min";
          };
        };

        systemd.services.paseo-forward = {
          description = "Forward the Paseo web UI out of its sandbox";

          wantedBy = singleton "paseo.service";
          after = singleton "paseo.service";
          partOf = singleton "paseo.service";
          unitConfig.ConditionPathExists = secretFiles;

          environment.HOME = "/root";

          serviceConfig = {
            ExecStart = "${getExe openshell} forward service paseo --target-port ${toString cfg.port} --local 0.0.0.0:${toString cfg.port}";

            Restart = "always";
            RestartSec = 5;
          };
        };

        networking.firewall.allowedTCPPorts = singleton cfg.port;
      };
    };
}
