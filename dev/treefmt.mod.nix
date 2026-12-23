{ inputs, ... }:
{
  perSystem =
    { lib, pkgs, ... }:
    let
      inherit (lib.lists) singleton;
      inherit (lib.options) mkOption;
      inherit (lib.types) raw;
    in
    {
      options.dev.treefmt = mkOption {
        type = raw;
        description = "The shared treefmt configuration.";
      };

      config.dev.treefmt = inputs.treefmt-nix.lib.evalModule pkgs {
        projectRootFile = "flake.nix";
        programs = {
          nixfmt.enable = true;
          deadnix.enable = true;
          prettier = {
            enable = true;
            includes = [
              "*.yml"
              "*.yaml"
              "*.json"
              "*.md"
            ];
          };
          statix = {
            enable = true;
            disabled-lints = singleton "repeated_keys";
          };
        };
      };
    };
}
