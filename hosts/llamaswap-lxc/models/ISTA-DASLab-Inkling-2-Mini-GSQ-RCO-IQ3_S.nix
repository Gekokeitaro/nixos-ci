# Base battery 2026-12-01, llama.cpp 1.1.0 b12774-1715275, `-t 8` grid: -b 2048 -ub 512 read
# pp512 114.75 ± 0.73, pp4096 81.91 ± 1.26, tg128 13.63 ± 0.16 t/s. The battery's own `-t 1`
# table is not a serving-thread winner.
# Source: llama-bench-runner/measurements/inkling-2-mini-gsq-rco-iq3_s/base.md.
# Serving pair 2026-12-02, same build, ctx 32768: `-b 2048 -ub 512` never finished a
# 2401-token prompt (38 min of CPU, no first batch in 1189 s), while `-b 256 -ub 128` served
# the same prompt at pp 65.82 and tg 11.84 t/s. The grid row above is one 512-token
# ubatch; the pair is not usable past it, so the entry takes 256/128.
# Window: 32768 is the 32k floor; the ceiling from 32k to 64k is owed after deployment.
# No --spec-*: mtp=absent, and the single ngram-mod arm lost 23 % at the 14302/14336 MiB
# allowance; the ngram family is unswept. KV measured 2026-12-04 at 32768 with the served
# pair and 8 threads: `q8_0/q8_0` reads 7.79 t/s against 5.87 `f16/f16` (+33 %) and takes
# 571 MiB less, `q8_0/q4_0` 8.02 (+37 %) with 727 MiB less; d0 cost 1.5-1.8 %. The entry
# serves q8_0/q8_0 while the full ngram grid runs; q4_0 on V still owes CORE for quality
# (spec.md; KV supplement in base.md).
{llama-server, modelLib}: let
  model = "/models/ista-daslab-inkling-2-mini/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf";
in {
  "ISTA-DASLab Inkling-2-Mini-GSQ-RCO-IQ3_S" = {
    name = "ISTA-DASLab Inkling-2-Mini-GSQ-RCO-IQ3_S";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 256 -ub 128 -ctk q8_0 -ctv q8_0
      --ctx-size 32768
    '';
    ttl = 600;
  };
}
