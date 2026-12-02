# Base battery 2026-12-01, llama.cpp 1.1.0 b12774-1715275, `-t 8` grid: -b 2048 -ub 512 read
# pp512 114.75 ± 0.73, pp4096 81.91 ± 1.26, tg128 13.63 ± 0.16 t/s. The battery's own `-t 1`
# table is not a serving-thread winner.
# Source: llama-bench-runner/measurements/inkling-2-mini-gsq-rco-iq3_s/base.md.
# Window: 32768 is the 32k floor; the ceiling from 32k to 64k is owed after deployment.
# No --spec-* yet: no speculative probe of this GGUF has run.
{llama-server, modelLib}: {
  "ISTA-DASLab Inkling-2-Mini-GSQ-RCO-IQ3_S" = {
    name = "ISTA-DASLab Inkling-2-Mini-GSQ-RCO-IQ3_S";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model /models/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 2048 -ub 512 -ctk f16 -ctv f16
      --ctx-size 32768
    '';
    ttl = 600;
  };
}
