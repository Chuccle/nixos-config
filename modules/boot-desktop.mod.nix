{ self, ... }:
{
  flake.nixosModules.boot-desktop =
    { lib, ... }:
    let
      inherit (lib.lists) singleton;
    in
    {
      imports = singleton self.nixosModules.boot;

      boot = {
        loader.systemd-boot.consoleMode = "keep";
        loader.timeout = 0;

        consoleLogLevel = 3;
        kernelParams = singleton "quiet";

        plymouth = {
          enable = true;
          theme = "spinner";
        };
      };
    };
}
