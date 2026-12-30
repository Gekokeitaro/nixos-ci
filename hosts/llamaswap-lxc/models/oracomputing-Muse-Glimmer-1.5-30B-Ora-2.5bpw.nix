# Muse Glimmer 1.5 30B Ora 2.5bpw: base battery 20261229T210956Z-2f597a, default threads.
# Ora/Meta sampling. The text probe overrides the served temperature with zero.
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
  "Ora Computing Muse Glimmer 1.5 30B MMProj Ora 2.5bpw" = {
    name = "Ora Computing Muse Glimmer 1.5 30B MMProj Ora 2.5bpw";
    inherit filters;
    cmd = ''
      ${commonCmd}
      --mmproj /models/ora-computing-muse-glimmer/mmproj-Muse-Glimmer-1.5-30B-Q4_K_M.gguf
    '';
  };

  "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw" = {
    name = "Ora Computing Muse Glimmer 1.5 30B Ora 2.5bpw";
    inherit filters;
    cmd = commonCmd;
  };
}
