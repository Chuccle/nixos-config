{
  flake.homeModules.desktop-programs.programs = {
    bottom.enable = true;
    nushell.enable = true;

    starship = {
      enable = true;
      integrations.nushell.enable = true;
    };

    zoxide = {
      enable = true;
      integrations.nushell.enable = true;
    };
  };
}
