{pkgs}: let
  rev = "fb0b4a3cfdf4f810592f1bdb3d02dd1f10fa8949";
  sha256 = "fe57db20a8cbc49747499dad31ce47db594b46d18c50e18f6ba82a3018d9fcf6";
in
  pkgs.stdenv.mkDerivation {
    pname = "radiance";
    version = "unstable-${builtins.substring 0 7 rev}";
    src = pkgs.fetchurl {
      url = "https://codeberg.org/StillDeadcode/radiance/archive/${rev}.tar.gz";
      inherit sha256;
    };

    nativeBuildInputs = [pkgs.cmake pkgs.ninja pkgs.patchelf];
    # Upstream Inkling uses a nonliteral format string.
    hardeningDisable = ["format"];
    cmakeBuildType = "Release";
    cmakeFlags = [
      "-DRAD_BUILD_TESTS=OFF"
      "-DRAD_WITH_FFMPEG=OFF"
    ];
  }
