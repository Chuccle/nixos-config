{
  inputs,
  self,
  ...
}:
{
  flake.nixosConfigurations.ai-vm = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      "${inputs.nixpkgs}/nixos/modules/virtualisation/proxmox-image.nix"
      self.nixosModules.security
      self.nixosModules.shell
      self.nixosModules.nix
      self.nixosModules.nuke-default-packages
      self.nixosModules.paseo

      (
        { pkgs, ... }:
        {
          proxmox.qemuConf = {
            name = "ai-vm";
            cores = 4;
            memory = 4096;
          };
          virtualisation.diskSize = 32 * 1024;

          shell.default = "bash";

          xdg.sounds.enable = false;
          xdg.mime.enable = false;
          xdg.icons.enable = false;
          fonts.fontconfig.enable = false;

          services.getty.autologinUser = "root";
          services.openssh.enable = false;

          services.paseo = {
            enable = true;
            hostnames = [ "codex.blorg.lan" ];
            apiKeyFile = "/etc/paseo/deepseek-key";
            passwordHashFile = "/etc/paseo/password-hash";

            allowedHosts = [
              "api.github.com"
              "codeload.github.com"
              "github.com"
              "objects.githubusercontent.com"
              "raw.githubusercontent.com"
              "release-assets.githubusercontent.com"

              "files.pythonhosted.org"
              "pypi.org"
              "registry.npmjs.org"
            ];

            tooling = with pkgs; [
              bashInteractive
              coreutils
              curl
              diffutils
              file
              findutils
              gawk
              gh
              git
              gnugrep
              gnumake
              gnused
              gnutar
              gzip
              jq
              nodejs_24
              patch
              procps
              python3
              ripgrep
              unzip
              which
              xz
            ];
          };

          nixpkgs.hostPlatform = "x86_64-linux";
          system.stateVersion = "27.05";
        }
      )
    ];
  };

  flake.packages.x86_64-linux.ai-vm = self.nixosConfigurations.ai-vm.config.system.build.VMA;
}
