{
  flake.nixosModules.security =
    { lib, ... }:
    let
      inherit (lib.lists) singleton;
    in
    {
      security = {
        doas.enable = true;
        doas.extraRules = singleton {
          groups = singleton "wheel";
          keepEnv = true;
          persist = true;
        };

        sudo.enable = false;
      };
    };
}
