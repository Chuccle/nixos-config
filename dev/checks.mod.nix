{ self, ... }:
{
  perSystem =
    { lib, pkgs, ... }:
    let
      inherit (lib.lists) singleton;

      lintCheck =
        name: package: command:
        pkgs.stdenvNoCC.mkDerivation {
          name = "${name}-check";
          src = self;
          nativeBuildInputs = singleton package;
          buildPhase = command;
          installPhase = "touch $out";
        };
    in
    {
      checks = {
        deadnix = lintCheck "deadnix" pkgs.deadnix "deadnix --fail .";
        actionlint = lintCheck "actionlint" pkgs.actionlint "actionlint .github/workflows/*.yml";
        statix = lintCheck "statix" pkgs.statix "statix check .";
      };
    };
}
