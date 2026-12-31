# Base battery 20261230T224332Z-251019 (llama.cpp 1.2.0, this GGUF with shared
# Unsloth UD-Q8_K_XL n-gram shard, guarded): -b 2048 -ub 512 -ctk f16 -ctv f16,
# default threads; tg64 base 21.14, pp4096 206.80, peak 11618 MiB. A 32k fill
# stayed at 12.47 GiB sampled process plus DRM; multi-turn fit is still owed.
# Guard 2026-12-30: direct load needs CPU PLE, lazy load and no managed memory.
{llama-server, modelLib}: {
  "Ora Computing Qwen4 35B A3B Ora 2.6bpw" = {
    name = "Ora Computing Qwen4 35B A3B Ora 2.6bpw";
    env = [modelLib.oraGpuEnv];
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${modelLib.oraModel}
      ${modelLib.deviceArgs}
      ${modelLib.oraGuardArgs}
      --cache-ram 0 --ctx-checkpoints 4
      -b 2048 -ub 512 -ctk f16 -ctv f16
      --ctx-size 32768
    '';
    filters = modelLib.mkFilters {
      default = modelLib.profiles.thinking // {presence_penalty = 0.0;};
    };
  };
}
