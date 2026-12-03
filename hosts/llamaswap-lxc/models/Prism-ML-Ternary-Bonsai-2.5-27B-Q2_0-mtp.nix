# Base battery 2026-12-02, llama.cpp 1.1.0 b12774-1715275, `-t 8` grid: -b 256 -ub 128 read
# pp512 64.94 ± 0.55, pp4096 62.27 ± 0.21, tg128 7.76 ± 0.02 t/s, the best pair in the grid;
# no other pair passed the base-preset gate (>= 15 % tg, or >= 10 % pp with <= 3 % tg loss).
# Source: llama-bench-runner/measurements/ternary-bonsai-2.5-27b-q2_0-mtp/base.md.
# Window: 32768 is served; the measured ceiling is 65536 (VmHWM 11968 MiB, margin 2368 MiB
# at the 14336 MiB allowance), raised only after the CACHE=1 full-fill pass, which is owed.
# Spec 2026-12-03, llama.cpp 1.1.0 b12774-1715275, TEMP 0.8, 32768 ctx: MTP is embedded, so
# draft-mtp is available without -md, but it reads 10.77 t/s against ngram's 23.62 (none 7.60).
# ngram triple 24:16:48 is 3.108x (acceptance 0.8110, RSS 10987 MiB); the default 24:48:64 is
# 2.451x. The pair draft-mtp,ngram-mod loses at 1.831x, in both orders. CORE -k 3 is owed.
# Source: llama-bench-runner/measurements/ternary-bonsai-2.5-27b-q2_0-mtp/spec.md and window.md.
{llama-server, modelLib}: {
  "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP" = {
    name = "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model /models/Ternary-Bonsai-2.5-27B-Q2_0-mtp.gguf
      --spec-type ngram-mod --spec-ngram-mod-n-match 24 --spec-ngram-mod-n-min 16 --spec-ngram-mod-n-max 48
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 32768
    '';
    ttl = 600;
  };
}
