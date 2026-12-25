{
  flake.nixosModules.nix.nix = {
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    settings = (import ../flake.nix).nixConfig // {
      auto-optimise-store = true;
    };
  };
}
