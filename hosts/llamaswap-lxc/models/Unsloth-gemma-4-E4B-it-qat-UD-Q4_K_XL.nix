{llama-server, modelLib}: let
  model = "/models/unsloth-gemma-E4B/gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf";
  draft = "/models/unsloth-gemma-E4B/mtp-gemma-4-E4B-it-F16.gguf";
in {
  "Unsloth Gemma 4 E4B IT QAT UD Q4_K_XL" = {
    name = "Unsloth Gemma 4 E4B IT QAT UD Q4_K_XL";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      # Spec 2026-11-24: the tuned draft alone, 1.847x at temp 1 (n-max 2, p-min 0.8). The
      # combination reads 1.684x, and ngram only helps the json class, where it copies the prompt.
      # llama-bench-runner/measurements/gemma-4-e4b-it-qat-ud-q4-k-xl.md.
      --spec-type draft-mtp
      # Trial 2026-12-28 (#34 option A): the vendor F16 draft against <unused49>; the Q8_0
      # draft looped (options C and E) and the draftless trial passed but gives up the speedup.
      --spec-draft-n-max 2 --spec-draft-p-min 0.8
      --spec-draft-sampling greedy
      -md ${draft}
      ${modelLib.deviceArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      # Window 2026-11-24: the GGUF's training context is 131072, and llama.cpp caps anything above
      # it, so 131072 is the real ceiling and the config says it. Load was 9364 MiB with the Q8_0
      # draft; the F16 draft is ~73 MiB larger.
      # llama-bench-runner/measurements/gemma-4-e4b-it-qat-ud-q4-k-xl/window.md
      --ctx-size 131072
      --temp 1 --top-p 0.95 --top-k 64
    '';
    # The six roles, from the shared library, so the parity suites can run on this id. The card's
    # verified truncation applies to every role — top_p 0.95, top_k 64, min_p 0, presence 0 — while
    # the per-role temperature stays the library's (per-task evidence). Measured: the bare id serves
    # 1.0/0.95/64; the implementer at 0.6 against 1.0 is a later question.
    # Trial 2026-12-28 (#34 logit_bias): ban token 55 (<unused49>), the id the draft proposes in
    # loops. A symptom cover, not a fix — spec.md keeps the mechanism open.
    filters = modelLib.mkFilters (
      builtins.mapAttrs (_: role: role // {
        top_p = 0.95;
        top_k = 64;
        min_p = 0.0;
        presence_penalty = 0.0;
        logit_bias = { "55" = -100; };
      }) modelLib.profiles.roles
    );
  };
}
