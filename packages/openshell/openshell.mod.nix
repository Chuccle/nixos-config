{
  perSystem =
    { pkgs, ... }:
    {
      packages.openshell = pkgs.callPackage ./package.nix { };
    };
}
