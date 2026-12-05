# 300626
# ./llama-bench --delay 2 --progress -m /models/Mellum2-12B-A2.5B-Instruct-MXFP4_MOE.gguf -ngl 99 -t 2 -b 512 -ub 256 -ctk q8_0 -ctv q4_0 -fa 1 -ncmoe 16
# LoRA 2026-11-23: /models/Qwen3.8-27B-pi-lora-F16.gguf (sha256 a64f9184…d7b67, 318 MB,
# FFN-only, architecture qwen35) applied at scale 1.0. Scale 0 through POST /lora-adapters is the
# adapter-free arm, no redeploy: skills/model-files/references/lora-adapters.md.
{llama-server, modelLib}: let
  model = "/models/davidau-qwen3.8-27b-tbrill/Qwen3.8-27B-Turbo-Brilliance-50X-RI-GSQ-RCO-IQ3_XXS-mtp.gguf";
  lora = "/models/_shared/adapters/Qwen3.8-27B-pi-lora-F16.gguf";
in {
  "David AU Qwen3.8 27B TBrill 50X RI GSQ RCO IQ3_XXS mtp" = {
    name = "David AU Qwen3.8 27B TBrill 50X RI GSQ RCO IQ3_XXS mtp";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      # Spec 2026-11-24, measured with the pi LoRA at 1.0 at this sampling: n-max 2 reads 1.394x
      # (code 1.493, json 1.406, prose 1.045, acceptance 0.645); the vendor's n-max 8 read 1.303x
      # and p-min made it slower. Embedded MTP heads (`mtp=embedded`), no draft model.
      # llama-bench-runner/measurements/qwen3.8-27b-turbo-brilliance-50x-ri-gsq-rco-iq3_xxs-mtp.md.
      ${modelLib.specArgs.mtp {
        nMin = 2;
        nMax = 2;
      }}
      --spec-draft-sampling greedy
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 65536
      # Window 2026-11-24, by decision: 64k. Measured at load, 65536 peaks at 15507 MiB — over the
      # 14336 frame (16 GiB budget minus the 2048 reserve) but under the 16 GiB soft ceiling; the
      # session pass (rss-ladder at 65536) is owed before any wider window is claimed.
      # llama-bench-runner/measurements/qwen3.8-27b-turbo-brilliance-50x-ri-gsq-rco-iq3_xxs-mtp.md.
      --temp 0.7 --top-k 64 --min-p 0.05 --top-p 0.95 --repeat-penalty 1.05
      --lora ${lora}
    '';
    # The six roles from the library, so the parity suites can run on this id; the bare id keeps
    # the DavidAU tester settings in `cmd` (temp .5-1, top_k 64, min_p .05, top_p .95) and the
    # card's tool-calling range (.6-.7). Since 2026-11-24 the roles carry the vendor's truncation
    # too — top_k 64, min_p .05, top_p .95 — with the library's per-role temperatures and budgets.
    # Research: Qwen3.8 card and the DavidAU card, 2026-11-23.
    filters = modelLib.mkFilters (
      builtins.mapAttrs (_: role: role // {
        top_k = 64;
        min_p = 0.05;
        top_p = 0.95;
      }) modelLib.profiles.roles
    );
    ttl = 600;
  };
}
