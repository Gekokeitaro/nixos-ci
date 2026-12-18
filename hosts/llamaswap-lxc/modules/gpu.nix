# The GPU side of the ROCm host: the environment the llama-swap unit carries into
# llama-server, and the runtime drivers it needs.
{pkgs, ...}: {
  systemd.services.llama-swap = {
    environment = {
      # Use main memory instead of failing when VRAM runs out.
      GGML_CUDA_ENABLE_UNIFIED_MEMORY = "1";
      # gfx1035 is not in the official ROCm list; force compatibility.
      # Remove if you move to the TheRock gfx103X-all binaries.
      HSA_OVERRIDE_GFX_VERSION = "10.3.0";
      MESA_SHADER_CACHE_DIR = "/var/cache/llama-swap";
      XDG_CACHE_HOME = "/var/cache/llama-swap";
    };
    serviceConfig = {
      CacheDirectory = "llama-swap";
    };
  };

  # Runtime GPU drivers.
  # The llama-cpp build already pulls them in as buildInputs via .override.
  hardware.graphics.extraPackages = with pkgs; [
    rocmPackages.clr
    rocmPackages.clr.icd
  ];
}
