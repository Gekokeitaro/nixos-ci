# Base battery 2026-12-02, llama.cpp 1.1.0 b12774-1715275, `-t 8` grid: -b 256 -ub 128 read
# pp512 64.94 ± 0.55, pp4096 62.27 ± 0.21, tg128 7.76 ± 0.02 t/s, the best pair in the grid;
# no other pair passed the base-preset gate (>= 15 % tg, or >= 10 % pp with <= 3 % tg loss).
# Source: llama-bench-runner/measurements/ternary-bonsai-2.5-27b-q2_0-mtp/base.md.
# Window: 32768 is the 32k floor; the ceiling from 32k to 64k is owed after deployment.
# No --spec-* yet: the GGUF carries MTP heads, but the probe waits until this entry is served.
{llama-server, modelLib}: {
  "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP" = {
    name = "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model /models/Ternary-Bonsai-2.5-27B-Q2_0-mtp.gguf
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 32768
    '';
    ttl = 600;
  };
}
