{llama-server, modelLib}: {
  "Unsloth Gemma 4 12B QAT UD Q4_K_XL (Instruct)" = {
    name = "Unsloth Gemma 4 12B QAT UD Q4_K_XL (Instruct)";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model /models/gemma-4-12B-it-qat-UD-Q4_K_XL.gguf
      ${modelLib.specArgs.mtp {draft = "/models/mtp-gemma-4-12B-it-Q8_0.gguf";}}
      ${modelLib.deviceArgs}
      --cache-ram 0 --ctx-checkpoints 4
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 32768
      --temp .6 --top-p 0.95 --top-k 20 --repeat-penalty 1.1
      --chat-template-kwargs '{"enable_thinking":false}'
    '';
    ttl = 600;
  };
}
