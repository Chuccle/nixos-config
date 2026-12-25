{
  flake.nixosModules.boot.boot = {
    loader.systemd-boot = {
      enable = true;
      editor = false;
    };

    loader.efi.canTouchEfiVariables = true;
    tmp.cleanOnBoot = true;
  };
}
