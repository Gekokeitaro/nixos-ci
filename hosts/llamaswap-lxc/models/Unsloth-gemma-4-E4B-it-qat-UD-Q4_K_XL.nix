{llama-server, modelLib}: let
  model = "/models/unsloth-gemma-E4B/gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf";
in {
  "Unsloth Gemma 4 E4B IT QAT UD Q4_K_XL" = {
    name = "Unsloth Gemma 4 E4B IT QAT UD Q4_K_XL";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      # Trial 2026-12-27 (#34 option D): test <unused49> without the draft.
      # Tuned MTP measured 1.847x at temp 1 and 65536 context on 2026-11-24.
      # llama-bench-runner/measurements/gemma-4-e4b-it-qat-ud-q4-k-xl/spec.md
      --spec-type none
      ${modelLib.deviceArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      # Window 2026-11-24: llama.cpp capped the slot at the training context of 131072.
      # Load without speculation: 8952 MiB.
      # llama-bench-runner/measurements/gemma-4-e4b-it-qat-ud-q4-k-xl/window.md
      --ctx-size 131072
      --temp 1 --top-p 0.95 --top-k 64
    '';
    # The six roles, from the shared library, so the parity suites can run on this id. The card's
    # verified truncation applies to every role — top_p 0.95, top_k 64, min_p 0, presence 0 — while
    # the per-role temperature stays the library's (per-task evidence). Measured: the bare id serves
    # 1.0/0.95/64; the implementer at 0.6 against 1.0 is a later question.
    filters = modelLib.mkFilters (
      builtins.mapAttrs (_: role: role // {
        top_p = 0.95;
        top_k = 64;
        min_p = 0.0;
        presence_penalty = 0.0;
      }) modelLib.profiles.roles
    );
  };
}
