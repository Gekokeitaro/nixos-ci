{pkgs}: let
  version = "10.2.0";
  requiredPaths = [
    "bin/hipcc"
    "bin/rocminfo"
    "lib/llvm/bin/clang++"
    "lib/libamdhip64.so"
    "lib/libhsa-runtime64.so"
    "lib/librocblas.so"
    "lib/libhipblas.so"
    "kpack/blas_lib_gfx1035.kpack"
    "lib/rocblas/library/Kernels.so-000-gfx1035.hsaco"
    "lib/llvm/amdgcn/bitcode/oclc_isa_version_1035.bc"
  ];
in
  pkgs.stdenv.mkDerivation {
    pname = "therock-gfx103x";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://stable.repo.amd.com/rocm/core/tarball/therock-dist-linux-gfx103X-all-10.2.0.tar.gz";
      hash = "sha256-5EZO0hYf+eUG/KWwkOk9BgK0iIZslPKShYqs402bpu4=";
    };

    # Extract straight into $out to avoid duplicating the ~2.9 GiB archive tree on CI.
    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    nativeBuildInputs = [pkgs.autoPatchelfHook];

    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.zlib
      pkgs.zstd
      pkgs.numactl
      pkgs.elfutils
      pkgs.libdrm
      pkgs.libxml2
      pkgs.expat
      pkgs.libcap
      pkgs.ncurses
      pkgs.bzip2
      pkgs.xz
      pkgs.sqlite
      pkgs.udev
    ];

    # Ignore only clearly optional or non-inference dependencies. Core HIP, HSA,
    # rocBLAS, hipBLAS and comgr runtimes must resolve cleanly during CI builds.
    autoPatchelfIgnoreMissingDeps = [
      "libpython3.*.so*"
      "libcuda.so*"
      "libnvidia*.so*"
      "libtinfo.so.5"
      "libcrypt.so.1"
    ];

    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      tar -xzf "$src" -C "$out"
      for rel in ${pkgs.lib.escapeShellArgs requiredPaths}; do
        test -e "$out/$rel" || {
          echo "therock: missing required path: $rel" >&2
          exit 1
        }
      done
      runHook postInstall
    '';

    preFixup = ''
      for dir in \
        "$out/lib/rocm_sysdeps/lib" \
        "$out/lib/host-math/lib" \
        "$out/lib/rdc/grpc/lib" \
        "$out/lib/llvm/lib"; do
        if [ -d "$dir" ]; then
          addAutoPatchelfSearchPath "$dir"
        fi
      done
    '';

    meta = {
      description = "Pinned AMD TheRock gfx103X-all ROCm SDK tarball for gfx1035 testing";
      homepage = "https://github.com/ROCm/TheRock";
      platforms = ["x86_64-linux"];
    };
  }
