# The GPU side of the host: the environment every backend profile shares, the vars the
# llama-swap unit carries into llama-server, and the runtime drivers that profile needs.
{
  pkgs,
  isLlamacppRocm ? false,
  ...
}: let
  lib = pkgs.lib;

  gpuEnv =
    {
      # Shared: use main memory instead of failing when VRAM runs out.
      GGML_CUDA_ENABLE_UNIFIED_MEMORY = "1";
      # Vulkan only: read in ggml-vulkan.cpp, inert on the ROCm host. Measured on
      # 2026-11-29 to cost about 6 % of tg128 and not to prevent a device loss;
      # kept because nothing is served there (hosts/llamaswap-lxc/AGENTS.md).
      GGML_VK_MAX_NODES_PER_SUBMIT = "1";
    }
    // lib.optionalAttrs isLlamacppRocm {
      # gfx1035 is not in the official ROCm list; force compatibility.
      # Remove if you move to the TheRock gfx103X-all binaries.
      HSA_OVERRIDE_GFX_VERSION = "10.3.0";
    }
    // lib.optionalAttrs (!isLlamacppRocm) {
      # RADV has better RDNA2 support than amdvlk.
      AMD_VULKAN_ICD = "RADV";
    };
in {
  systemd.services.llama-swap = {
    environment =
      {
        MESA_SHADER_CACHE_DIR = "/var/cache/llama-swap";
        XDG_CACHE_HOME = "/var/cache/llama-swap";
      }
      // gpuEnv;
    serviceConfig = {
      CacheDirectory = "llama-swap";
    };
  };

  # Runtime GPU drivers, depending on the chosen profile.
  # The llama-cpp build already pulls them in as buildInputs via .override.
  hardware.graphics.extraPackages = with pkgs;
    if isLlamacppRocm
    then [
      rocmPackages.clr
      rocmPackages.clr.icd
    ]
    else [
      vulkan-loader
    ];
}
