# Muse Glimmer 1.5 30B Ora 2.5bpw: base battery 20261229T210956Z-2f597a, default threads.
# Ora/Meta sampling. DFlash Q8_0 won n8n run 3060 at TEMP=1.0; CORE pending (#231).
{llama-server, modelLib}: let
  commonCmd = ''
    ${llama-server} --port ''${PORT}
    --model /models/ora-computing-muse-glimmer/Muse-Glimmer-1.5-30B-Ora-2.5bpw.gguf
    ${modelLib.deviceArgs}
    -b 256 -ub 256 -ctk f16 -ctv f16
    --ctx-size 32768
    --cache-ram 0 --ctx-checkpoints 4
    --temp 1.0 --top-p 0.95 --top-k 64
  '';
  filters = modelLib.mkFilters {
    default = {
      temperature = 1.0;
      top_p = 0.95;
      top_k = 64;
    };
  };
in {
  # Keep this ID sorted before the base: spec-log-probe.sh reads the first matching cmd.
  "Ora Computing Muse Glimmer 1.5 30B DFlash Ora 2.5bpw" = {
    name = "Ora Computing Muse Glimmer 1.5 30B DFlash Ora 2.5bpw";
    inherit filters;
    cmd = ''
      ${commonCmd}
      -md /models/ora-computing-muse-glimmer/dflash-Muse-Glimmer-1.5-30B-Q8_0.gguf
      --spec-type draft-dflash --spec-draft-n-max 1 -ngld 999
    '';
  };

  "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw" = {
    name = "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw";
    inherit filters;
    cmd = commonCmd;
  };
}
