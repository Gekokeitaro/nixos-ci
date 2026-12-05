# 300926
# 18GB VRAM: -ctk q4_0 -ctv q4_0 allows ~131K ctx
# --reasoning-effort medium: 91 think tokens vs 106 xhigh, ~+8% throughput
{llama-server, modelLib}: let
  model = "/models/prism-ml-ternary-bonsai-9b/Ternary-Bonsai-2-9B-Q2_0.gguf";
in {
  "Prism ML Ternary Bonsai 2 9B Q2_0" = {
    name = "Prism ML Ternary Bonsai 2 9B Q2_0";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      --spec-type ngram-mod --spec-ngram-mod-n-match 24 --spec-ngram-mod-n-min 16 --spec-ngram-mod-n-max 48
      ${modelLib.deviceArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 65536
      --dry-multiplier 0.4 --dry-base 1.75 --dry-allowed-length 2 --dry-penalty-last-n 2048
    '';

    filters = modelLib.mkFilters {
      default = modelLib.profiles.thinking;
      coding = modelLib.profiles.coding;
      instruct = modelLib.profiles.instruct // modelLib.profiles.noThink;
    };

    ttl = 600;
  };
}

# Spec 2026-12-02, llama.cpp 1.1.0 b12774-1715275, TEMP 1.0 under this entry's chain,
# 65536 ctx: the probe found no MTP heads, so ngram is the only family. 45-arm grid,
# none 21.41 t/s -> 23.16 t/s (1.082x, acceptance 0.7589, RSS 6268 MiB); refine round 1
# kept the point. The default triple 24:48:64 reads 1.018x, so the flags are +6.3% over it.
# Window with the spec stack: 65536 loads at VmHWM 4992 MiB, 9344 MiB under the allowance.
# Source: llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/spec.md and window.md.
# CORE -k 3 is owed: no evaluation has run on this client id.
