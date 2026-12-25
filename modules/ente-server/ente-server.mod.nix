{
  flake.nixosModules.ente-server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.attrsets)
        attrValues
        filterAttrs
        genAttrs
        mapAttrsToList
        ;
      inherit (lib.generators) toKeyValue;
      inherit (lib.lists) last singleton;
      inherit (lib.meta) getExe getExe';
      inherit (lib.modules) mkIf;
      inherit (lib.options) mkOption;
      inherit (lib.strings)
        fileContents
        hasPrefix
        removePrefix
        splitString
        ;
      inherit (lib.trivial) const;
      inherit (lib.types) bool str;

      cfg = config.services.ente-server;

      domain = name: "ente-${name}.${cfg.domain}";

      garageSettings = secretPath: {
        metadata_dir = "/var/lib/garage/meta";
        data_dir = "/var/lib/garage/data";

        replication_factor = 1;

        rpc_bind_addr = "[::]:3901";
        rpc_public_addr = "127.0.0.1:3901";
        rpc_secret_file = secretPath;

        s3_api = {
          s3_region = "garage";
          api_bind_addr = "[::]:3900";
          root_domain = ".s3.garage.localhost";
        };

        s3_web = {
          bind_addr = "[::]:3902";
          root_domain = ".web.garage.localhost";
          index = "index.html";
        };
      };

      garage = config.services.garage.settings;

      garageCliConfig =
        garageSettings (credential "garage-reconcile" "rpc_secret")
        |> (pkgs.formats.toml { }).generate "garage-cli.toml";

      s3Domain = domain "s3";

      toNginx = toKeyValue { mkKeyValue = name: value: "${name} ${toString value};"; };

      credential = unit: name: "/run/credentials/${unit}.service/${name}";

      credentialsOf =
        unit:
        cfg.secrets.files
        |> filterAttrs (name: _: hasPrefix "${unit}/" name)
        |> mapAttrsToList (name: { path, ... }: "${removePrefix "${unit}/" name}:${path}");

      sandbox = {
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        DevicePolicy = "closed";

        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        RestrictSUIDSGID = true;

        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        RestrictRealtime = true;

        RestrictNamespaces = true;
        LockPersonality = true;

        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];

        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
      };
    in
    {
      imports = singleton ./secrets.nix;

      options.services.ente-server = {
        enable = mkOption {
          type = bool;
          default = false;
          description = "Whether to run the Garage + Ente server stack.";
        };

        domain = mkOption {
          type = str;
          description = "Base domain; hosts are ente-<name>.<domain>.";
        };

        s3Address = mkOption {
          type = str;
          description = "Address for the S3 host entry.";
        };
      };

      config = mkIf cfg.enable {
        services = {
          # GARAGE
          garage = {
            enable = true;
            package = pkgs.garage_2;

            settings = credential "garage" "rpc_secret" |> garageSettings;
          };

          # ENTE
          ente = {
            web = {
              enable = true;
              domains = genAttrs [
                "accounts"
                "albums"
                "cast"
                "photos"
              ] domain;
            };

            api = {
              enable = true;
              nginx.enable = true;
              enableLocalDB = true;
              domain = domain "api";

              settings = {
                s3.b2-eu-cen = {
                  are_local_buckets = true;
                  use_path_style_urls = true;
                  endpoint = "https://${s3Domain}";
                  region = garage.s3_api.s3_region;
                  bucket = "ente";

                  key._secret = credential "ente" "s3-access-key-id";
                  secret._secret = credential "ente" "s3-secret-access-key";
                };

                key = {
                  encryption._secret = credential "ente" "encryption-key";
                  hash._secret = credential "ente" "encryption-hash-key";
                };

                jwt.secret._secret = credential "ente" "jwt-secret";
              };
            };
          };

          # SECRETS
          ente-server.secrets.files =
            let
              openssl = getExe pkgs.openssl;

              enteKey = field: /* bash */ ''
                ${getExe' pkgs.museum "gen-random-keys"} \
                  | ${getExe' pkgs.gnugrep "grep"} '^${field}:' \
                  | ${getExe' pkgs.coreutils "cut"} -d' ' -f2
              '';
            in
            {
              "garage/rpc_secret".script = "${openssl} rand -hex 32";

              "ente/encryption-key".script = enteKey "key\\.encryption";
              "ente/encryption-hash-key".script = enteKey "key\\.hash";
              "ente/jwt-secret".script = enteKey "jwt\\.secret";

              "ente/s3-access-key-id" = { };
              "ente/s3-secret-access-key" = { };
            };

          # NGINX
          nginx = {
            recommendedProxySettings = true;

            virtualHosts =
              (
                genAttrs (attrValues config.services.ente.web.domains ++ singleton s3Domain)
                <| const {
                  forceSSL = false;
                }
              )
              // {
                ${s3Domain}.locations."/" = {
                  proxyPass = "http://127.0.0.1:${garage.s3_api.api_bind_addr |> splitString ":" |> last}";

                  extraConfig = toNginx {
                    client_max_body_size = 0;
                    proxy_buffering = "off";
                    proxy_request_buffering = "off";
                  };
                };
              };
          };
        };

        systemd.services = {
          garage = {
            after = [
              "secrets-bootstrap.service"
              "systemd-tmpfiles-setup.service"
            ];

            requires = singleton "secrets-bootstrap.service";

            serviceConfig = sandbox // {
              LoadCredential = credentialsOf "garage";
            };
          };

          ente = {
            after = [
              "garage-reconcile.service"
              "garage.service"
              "secrets-bootstrap.service"
            ];

            requires = [
              "garage-reconcile.service"
              "garage.service"
              "secrets-bootstrap.service"
            ];

            serviceConfig.LoadCredential = credentialsOf "ente";
          };

          # GARAGE RECONCILIATION
          garage-reconcile = {
            description = "Reconcile the Garage layout, key and bucket for Ente";

            after = [
              "garage.service"
              "secrets-bootstrap.service"
            ];

            requires = [
              "garage.service"
              "secrets-bootstrap.service"
            ];

            wantedBy = singleton "multi-user.target";

            serviceConfig = sandbox // {
              Type = "oneshot";
              RemainAfterExit = true;
              UMask = "0077";

              ExecStart =
                getExe
                <| pkgs.writeShellApplication {
                  name = "garage-reconcile";
                  runtimeInputs = [
                    pkgs.coreutils
                    config.services.garage.package
                    pkgs.jq
                  ];
                  text = fileContents ./garage-reconcile.sh;
                };

              Restart = "on-failure";
              RestartSec = "10s";

              LoadCredential = singleton "rpc_secret:${cfg.secrets.files."garage/rpc_secret".path}";

              ProtectHome = "tmpfs";

              ReadWritePaths = singleton cfg.secrets.directory;
            };

            environment = {
              GARAGE_CONFIG_FILE = garageCliConfig;

              BUCKET = config.services.ente.api.settings.s3.b2-eu-cen.bucket;
              KEY_NAME = "ente-key";
              DATA_DIR = garage.data_dir;
              RPC_ADDR = garage.rpc_public_addr;

              CORS_RULES =
                pkgs.writers.writeJSON "ente-bucket-cors.json"
                <| singleton {
                  AllowedOrigin = singleton "*";
                  AllowedMethod = [
                    "DELETE"
                    "GET"
                    "HEAD"
                    "POST"
                    "PUT"
                  ];
                  AllowedHeader = singleton "*";
                  ExposeHeader = singleton "ETag";
                };

              ACCESS_KEY_FILE = cfg.secrets.files."ente/s3-access-key-id".path;
              SECRET_KEY_FILE = cfg.secrets.files."ente/s3-secret-access-key".path;
            };
          };
        };

        networking.firewall.allowedTCPPorts = singleton 80;

        networking.hosts.${cfg.s3Address} = singleton s3Domain;
      };
    };
}
