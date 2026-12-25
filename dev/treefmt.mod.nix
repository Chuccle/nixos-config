{ inputs, lib, ... }:
let
  inherit (lib.lists) singleton;
in
{
  imports = singleton inputs.treefmt-nix.flakeModule;

  perSystem.treefmt.programs = {
    nixfmt.enable = true;
    prettier = {
      enable = true;
      includes = [
        "*.yml"
        "*.yaml"
        "*.json"
        "*.md"
      ];
    };
  };
}
