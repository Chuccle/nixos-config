{ self, ... }:
{
  flake.nixosModules.openshell =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.lists) singleton;
      inherit (lib.meta) getExe getExe';
      inherit (lib.modules) mkIf;
      inherit (lib.options) mkOption;
      inherit (lib.types) bool package;

      cfg = config.services.openshell;
      toml = pkgs.formats.toml { };
      tlsDir = "/var/lib/openshell/tls";
    in
    {
      options.services.openshell = {
        enable = mkOption {
          type = bool;
          default = false;
          description = "Whether to run the OpenShell gateway, with Docker as its sandbox runtime.";
        };

        package = mkOption {
          type = package;
          default = self.packages.${pkgs.stdenv.hostPlatform.system}.openshell;
          description = "OpenShell package to run.";
        };

        settings = mkOption {
          inherit (toml) type;
          default = { };
          description = "Contents of gateway.toml.";
        };
      };

      config = mkIf cfg.enable {
        environment.systemPackages = singleton cfg.package;

        virtualisation.docker.enable = true;

        services.openshell.settings.openshell = {
          version = 2;
          gateway.compute_driver = "docker";
        };

        # Clients find the gateway here, and root's certificate in /root/.config
        environment.etc = {
          "openshell/active_gateway".text = "openshell";
          "openshell/gateways/openshell/metadata.json".source =
            pkgs.writers.writeJSON "openshell-gateway-metadata.json"
              {
                name = "openshell";
                gateway_endpoint = "https://127.0.0.1:17670";
                is_remote = false;
                gateway_port = 0;
                auth_mode = "mtls";
              };
        };

        systemd.services.openshell-gateway = {
          description = "OpenShell gateway";

          wantedBy = singleton "multi-user.target";
          after = [
            "docker.service"
            "network-online.target"
          ];
          requires = singleton "docker.service";
          wants = singleton "network-online.target";

          environment = {
            HOME = "/root";
            XDG_STATE_HOME = "/var/lib";
            OPENSHELL_GATEWAY_CONFIG = toml.generate "gateway.toml" cfg.settings;
            OPENSHELL_LOCAL_TLS_DIR = tlsDir;
          };

          serviceConfig = {
            StateDirectory = "openshell";
            StateDirectoryMode = "0700";
            UMask = "0077";

            ExecStartPre = "${getExe' cfg.package "openshell-gateway"} generate-certs --output-dir ${tlsDir} --server-san host.openshell.internal";
            ExecStart = getExe' cfg.package "openshell-gateway";

            # The first start pulls the runtime images before it listens
            ExecStartPost =
              getExe
              <| pkgs.writeShellApplication {
                name = "openshell-gateway-ready";
                runtimeInputs = singleton cfg.package;
                text = /* bash */ ''
                  until openshell sandbox list >/dev/null 2>&1; do
                    sleep 1
                  done
                '';
              };
            TimeoutStartSec = "15min";

            Restart = "on-failure";
            RestartSec = 5;
          };
        };
      };
    };
}
