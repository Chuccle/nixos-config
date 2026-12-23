{
  flake.nixosModules.shell =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib.attrsets) attrNames;
      inherit (lib.lists) singleton;
      inherit (lib.options) mkOption;
      inherit (lib.types) enum;

      shells = { inherit (pkgs) bash nushell zsh; };
    in
    {
      options.shell.default = mkOption {
        type = enum (attrNames shells);
        description = "Default login shell for all users.";
        example = "nushell";
      };

      config = {
        environment.shells = singleton config.users.defaultUserShell;
        users.defaultUserShell = shells.${config.shell.default};

        programs.zsh.enable = config.shell.default == "zsh";
      };
    };
}
