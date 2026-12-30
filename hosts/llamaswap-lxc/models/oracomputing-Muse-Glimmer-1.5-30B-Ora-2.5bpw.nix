# Muse Glimmer 1.5 30B Ora 2.5bpw: base battery 20261229T210956Z-2f597a, default threads.
# Ora/Meta sampling. DFlash probe 20261230T061343Z-1c40cf: llama-server 1.2.0 aborted in get_sub_batch.
{llama-server, modelLib}: {
  "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw" = {
    name = "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw";
    filters = modelLib.mkFilters {
      default = {
        temperature = 1.0;
        top_p = 0.95;
        top_k = 64;
      };
    };
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model /models/ora-computing-muse-glimmer/Muse-Glimmer-1.5-30B-Ora-2.5bpw.gguf
      ${modelLib.deviceArgs}
      -b 256 -ub 256 -ctk f16 -ctv f16
      --ctx-size 32768
      --cache-ram 0 --ctx-checkpoints 4
      --temp 1.0 --top-p 0.95 --top-k 64
    '';
  };
}
