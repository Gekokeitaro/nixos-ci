# Base battery 2026-12-02, llama.cpp 1.1.0 b12774-1715275, `-t 8` grid: -b 256 -ub 128 read
# pp512 64.94 ± 0.55, pp4096 62.27 ± 0.21, tg128 7.76 ± 0.02 t/s, the best pair in the grid;
# no other pair passed the base-preset gate (>= 15 % tg, or >= 10 % pp with <= 3 % tg loss).
# Source: llama-bench-runner/measurements/ternary-bonsai-2.5-27b-q2_0-mtp/base.md.
# Window: 32768 is served; the measured ceiling is 65536 (VmHWM 11968 MiB, margin 2368 MiB
# at the 14336 MiB allowance, measured at the 24:16:48 triple; the adopted 48:8:64 adds
# ~30 MiB, so read the margin as 2338 MiB), raised only after the CACHE=1 full-fill pass, owed.
# Spec 2026-12-03, llama.cpp 1.1.0 b12774-1715275, TEMP 0.8, 32768 ctx: MTP is embedded, so
# draft-mtp is available without -md, but it reads 10.77 t/s against ngram's 32.6 (none 7.7).
# ngram 48:8:64 over the full 45-arm grid plus three refine rounds is 4.235x, acceptance
# 0.9384, RSS 11017 MiB, per class prose 4.230 / code 5.042 / json 5.148. The four-arm
# shortcut's 24:16:48 was 3.108x: the shortcut's corner of the family costs 36 %. 48:8:56
# reads a higher pooled figure with prose 35 % down, and the per-class floor rejects it.
# The pair draft-mtp,ngram-mod was measured at both triples: 1.831x at 24:16:48 and
# 1.907x here, 55 % under ngram solo, and the stronger triple also takes back the prose
# class MTP won at the shortcut's point. CORE -k 3 is owed.
# Source: llama-bench-runner/measurements/ternary-bonsai-2.5-27b-q2_0-mtp/spec.md and window.md.
{llama-server, modelLib}: let
  model = "/models/prism-ml-ternary-bonsai-27b/Ternary-Bonsai-2.5-27B-Q2_0-mtp.gguf";
in {
  "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP" = {
    name = "Prism ML Ternary Bonsai 2.5 27B Q2_0 MTP";
    cmd = ''
      ${llama-server} --port ''${PORT}
      --model ${model}
      --spec-type ngram-mod --spec-ngram-mod-n-match 48 --spec-ngram-mod-n-min 8 --spec-ngram-mod-n-max 64
      ${modelLib.deviceArgs}
      ${modelLib.checkpointArgs}
      -b 256 -ub 128 -ctk f16 -ctv f16
      --ctx-size 32768
    '';
    ttl = 600;
  };
}
