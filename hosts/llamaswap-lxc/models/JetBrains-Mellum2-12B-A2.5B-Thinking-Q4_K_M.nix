# 300626
# ./llama-bench --delay 2 --progress -m /models/Mellum2-12B-A2.5B-Instruct-MXFP4_MOE.gguf -ngl 99 -t 2 -b 512 -ub 256 -ctk q8_0 -ctv q4_0 -fa 1 -ncmoe 16
{llama-server, modelLib}: let
  model = "/models/jetbrains-mellum2-12b/Mellum2-12B-A2.5B-Thinking-Q4_K_M.gguf";
in {
  "JetBrains Mellum2 12B A2.5B Thinking Q4_K_M" = {
    name = "JetBrains Mellum2 12B A2.5B Thinking Q4_K_M";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      ${modelLib.deviceArgs}
      -b 256 -ub 256 -ctk f16 -ctv f16
      --ctx-size 65536
      --temp 0.6 --top-p 0.95 --top-k 20
    '';
    ttl = 600;
  };
}
