# pi-loop-police: the loop detector the harness already classifies (`loops.js`'s
# `blocked` state). The run user cannot install it from npm — the fence allows the
# gateway and nothing else — so the npm tarball is unpacked into the store and the
# module copies it into each user's `~/.pi/agent/extensions/`, which pi discovers.
#
# The package has no dependencies and no build step; only the tarball is fetched.
# Bump `version` and `hash` together when the extension changes.
{pkgs}: let
  version = "1.14.1";
in
  pkgs.stdenvNoCC.mkDerivation {
    pname = "pi-loop-police";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/pi-loop-police/-/pi-loop-police-${version}.tgz";
      hash = "sha256-uQbLsAFvJVSyavbnNOJ9ynX/2hx4P7lXKaXycH4zbP8=";
    };

    dontBuild = true;
    sourceRoot = "package";

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r . $out/
      runHook postInstall
    '';
  }
