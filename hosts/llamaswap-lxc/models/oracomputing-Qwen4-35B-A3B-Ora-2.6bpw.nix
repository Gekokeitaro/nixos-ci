# Base battery 20261230T224332Z-251019 (llama.cpp 1.2.0, this GGUF with shared
# Unsloth UD-Q8_K_XL n-gram shard, guarded): -b 2048 -ub 512 -ctk f16 -ctv f16,
# default threads; tg64 base 21.14, pp4096 206.80, peak 11618 MiB. A 32k fill
# stayed at 12.47 GiB sampled process plus DRM; multi-turn fit is still owed.
# Guard 2026-12-30: direct load needs CPU PLE, lazy load and no managed memory.
{llama-server, modelLib}: let
  env = [modelLib.oraGpuEnv];
  commonCmd = ''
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
in {
  # Independent CORE diagnostics at TEMP=1.0: DFlash2 (3055) and MTP (3005).
  "Ora Computing Qwen4 35B A3B DFlash2 Ora 2.6bpw" = {
    name = "Ora Computing Qwen4 35B A3B DFlash2 Ora 2.6bpw";
    inherit env filters;
    cmd = ''
      ${commonCmd}
      -md /models/ora-computing-qwen4-35b-a3b/Qwen4-35B-A3B-DFlash2-Q8_0.gguf
      --spec-type draft-dflash --spec-draft-n-max 1
    '';
  };

  "Ora Computing Qwen4 35B A3B MTP Ora 2.6bpw" = {
    name = "Ora Computing Qwen4 35B A3B MTP Ora 2.6bpw";
    inherit env filters;
    cmd = ''
      ${commonCmd}
      -md /models/ora-computing-qwen4-35b-a3b/mtp-Qwen4-35B-A3B-Q4_0.gguf
      --spec-type draft-mtp --spec-draft-n-max 2
    '';
  };

  "Ora Computing Qwen4 35B A3B Ora 2.6bpw" = {
    name = "Ora Computing Qwen4 35B A3B Ora 2.6bpw";
    inherit env filters;
    cmd = commonCmd;
  };
}
