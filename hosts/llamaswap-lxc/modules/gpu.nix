# The GPU side of the ROCm host: the environment the llama-swap unit carries into
# llama-server, and the runtime drivers it needs.
{
  pkgs,
  rocmSdk ? null,
  ...
}: {
  systemd.services.llama-swap = {
    environment =
      {
        # Use main memory instead of failing when VRAM runs out.
        GGML_CUDA_ENABLE_UNIFIED_MEMORY = "1";
        MESA_SHADER_CACHE_DIR = "/var/cache/llama-swap";
        XDG_CACHE_HOME = "/var/cache/llama-swap";
      }
      // pkgs.lib.optionalAttrs (rocmSdk == null) {
        # gfx1035 is not in the official ROCm list; force compatibility on nixpkgs ROCm.
        # Omitted on TheRock because the gfx103X-all tarball ships native gfx1035 kernels.
        HSA_OVERRIDE_GFX_VERSION = "10.3.0";
      };
    serviceConfig = {
      CacheDirectory = "llama-swap";
    };
  };

  # Runtime GPU drivers.
  # The llama-cpp build already pulls them in as buildInputs via .override.
  hardware.graphics.extraPackages =
    if rocmSdk != null
    then [rocmSdk]
    else [
      pkgs.rocmPackages.clr
      pkgs.rocmPackages.clr.icd
    ];
}
