{
  pkgs,
  rocmSdk ? null,
}: let
  rocm = pkgs.rocmPackages;
  sdk =
    if rocmSdk != null
    then rocmSdk
    else
      pkgs.buildEnv {
        name = "radiance-rocm";
        paths = [rocm.clr rocm.rocm-runtime rocm.rocm-comgr rocm.rocm-device-libs];
        pathsToLink = ["/bin" "/include" "/lib" "/amdgcn"];
      };
  hipCompiler =
    if rocmSdk != null
    then "${rocmSdk}/lib/llvm/bin/clang++"
    else "${rocm.clr.hipClangPath}/clang++";
  rev = "fb0b4a3cfdf4f810592f1bdb3d02dd1f10fa8949";
  sha256 = "73ba9566affa02429f3a5610dcaeb7011774118539ef54c7391def36b22500a3";
in
  pkgs.stdenv.mkDerivation {
    pname = "radiance";
    version = "unstable-${builtins.substring 0 7 rev}";
    src = pkgs.fetchurl {
      # Temporary read-only mirror until upstream completes its migration (ADR 0024).
      url = "https://git.stilldeadco.de/radiance/radiance-ro/archive/${rev}.tar.gz";
      inherit sha256;
    };

    nativeBuildInputs = [pkgs.cmake pkgs.ninja pkgs.patchelf];
    # Upstream Inkling uses a nonliteral format string.
    hardeningDisable = ["format"];
    cmakeBuildType = "Release";
    buildInputs =
      if rocmSdk != null
      then [rocmSdk]
      else [rocm.clr rocm.rocm-runtime rocm.rocm-comgr];
    env.ROCM_PATH = "${sdk}";
    cmakeFlags = [
      "-DRAD_BUILD_TESTS=OFF"
      "-DRAD_WITH_FFMPEG=OFF"
      "-DRAD_WITH_HIP=ON"
      "-DRAD_GPU_TARGETS=gfx1035"
      "-DCMAKE_HIP_ARCHITECTURES=gfx1035"
      "-DCMAKE_HIP_COMPILER=${hipCompiler}"
      "-DCMAKE_HIP_COMPILER_ROCM_ROOT=${sdk}"
      "-DCMAKE_HIP_FLAGS=--rocm-path=${sdk}"
      "-DRAD_HIPCC=${sdk}/bin/hipcc"
      "-DRAD_HIP_RUNTIME=${sdk}/lib/libamdhip64.so"
      "-DRAD_HSA_RUNTIME=${sdk}/lib/libhsa-runtime64.so"
    ];
    postFixup = ''
      test -s $out/share/radiance/kernels/libr2d.so
      find "$out" -type f \( -perm -0100 -o -name '*.so*' \) | while read -r f; do
        if head -c4 "$f" | grep -q ELF; then
          patchelf --add-rpath "${sdk}/lib:$out/lib" "$f"
        fi
      done
    '';
  }
