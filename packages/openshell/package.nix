{
  autoPatchelfHook,
  dpkg,
  fetchurl,
  lib,
  stdenv,
}:
let
  inherit (lib.licenses) asl20;
  inherit (lib.lists) singleton;
  inherit (lib.sourceTypes) binaryNativeCode;
in
# nixpkgs has only the client; this adds the gateway and its Docker driver
stdenv.mkDerivation (finalAttrs: {
  pname = "openshell";
  version = "0.1.12";

  src = fetchurl {
    url = "https://github.com/ai-openshell/openshell/releases/download/v${finalAttrs.version}/openshell_${finalAttrs.version}-1_amd64.deb";
    hash = "sha256-VpVWWEwX8qTnmpnM8qsGmaUTgZ9kCROyBHFZZv8dc4Q=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
  ];

  buildInputs = singleton stdenv.cc.cc.lib;

  # The gateway looks for its driver next to its own binary
  installPhase = /* bash */ ''
    runHook preInstall

    install -Dm755 -t $out/bin \
      usr/bin/openshell \
      usr/bin/openshell-gateway \
      usr/libexec/openshell/openshell-driver-docker

    runHook postInstall
  '';

  meta = {
    description = "Sandbox runtime for autonomous agents";
    homepage = "https://github.com/ai-openshell/openshell";
    license = asl20;
    mainProgram = "openshell";
    platforms = singleton "x86_64-linux";
    sourceProvenance = singleton binaryNativeCode;
  };
})
