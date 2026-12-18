# ADR 0006 — the Vulkan profile is a bench, never a serving fallback

**Date**: 2026-11-29

**Status**: Accepted. Superseded by [ADR 0021](0021-retire-vulkan-backend.md).

## Context

`nixos-llamaswap-vulkan` exists as the second build of the same configuration, switched
by hand or by a dispatch (`docs/adr/0004`, `docs/adr/0005`). It was kept on the table
for one reason: some families abort on ROCm with this GPU class — PrismML's ternary
Bonsai states it in its own `KNOWN_ISSUES.md` ("ROCm/HIP aborts on consumer RDNA2 GPUs,
for example gfx1030"; this host is `gfx1035` presented as `gfx1030`). The profile was
the escape hatch for serving those.

Three batteries on the reference GGUF (`Qwen3.5-9B-UD-Q4_K_XL`, build `b12774-1715275`)
were meant to turn that into a measurement. Each one killed the device:

| run | arm | died after | signature |
|---|---|---|---|
| 2026-11-27 | no cap (the battery ran outside `gpuEnv`) | 70 rows, 63 min, first `-b 4096` row | `ring comp_1.1.0 timeout`, failed ring reset, MODE2 reset, `Failed to initialize parser -125!` |
| 2026-11-29 | `GGML_VK_MAX_NODES_PER_SUBMIT=1` (the served configuration) | 42 rows, 37 min, first `-b 4096` row | `vk::DeviceLostError`, same reset chain |
| 2026-11-29 | `-lm mmap` (upstream #27360's fix for this exact GPU) | 1 row, 99 s, first step's `pp512` | `GPUVM fault … CLIENT_ID: (SQC (data))`, `device fault`, then `device lost` |

After each loss the device is unusable: `tg64` falls to about 0.4× with the top clock
state selected and the GPU idle, and the kernel's own message says it — *"device wedged,
but recovered through reset"* — followed by a parser that cannot initialise. A container
restart does not clear it; the Proxmox host must be power-cycled.

**The bench is not isolated from production.** Both containers are passed the same
`/dev/dri` on one Proxmox host, so the wedge takes the serving host with it. Measured
2026-11-29, minutes after the `mmap` arm: on `nixos-llamaswap-rocm`, `tg64` read **1.85**
and `pp16` **25.98**, against the host's usual ~11.6 and ~87, while `llama-swap` was
still up and answering. A Vulkan experiment is therefore a serving outage of unknown
length, ending in a physical power cycle.

## Decision

1. The Vulkan profile stays as an **experimental bench only**. No model is served on it,
   and the park is not extended with a model on the grounds that it needs Vulkan.
2. The third arm (uncapped with `GGML_VK_SERIALIZE_SUBMISSIONS=1`) is abandoned. It only
   names the tensor that timed out; it changes no verdict and costs another outage.
3. A GGUF that cannot run on ROCm is recorded as **not servable on this hardware**. It is
   not moved to Vulkan to be measured.
4. A future Vulkan experiment is scheduled as a **GPU outage**: it takes the serving host
   down, and it ends with a power cycle.

## Rationale

Three runs, three different configurations, three different failure timings, one class:
the kernel faults the compute context and RADV cancels it. The knobs are excluded
individually — the cap does not help (and costs ~6 % of `tg128`), the reported `mmap`
workaround fails faster, and the `-b 4096` row is a correlate of time under load rather
than a cause, since the last run died before reaching it. Upstream reports the same wall
on shared-memory iGPUs (#27306: the cap *"is not enough"*; #27076: large context can
hard-lock the machine). Nothing we can set changes it.

The decisive argument is not the failure, it is the blast radius: the bench shares the
device with the host that serves. An experiment whose failure mode is "production runs
at 16 % until someone pulls the plug" is not a fallback.

## Consequences

- Models that only work on Vulkan — Bonsai is the named case — leave the candidate park
  while ROCm is the only backend. The reason is recorded here, not rediscovered.
- The Vulkan packaging cleanups (`-DGGML_CUDA_FA_ALL_QUANTS` under `lib.optionals`, the
  `-DGGML_VULKAN=ON` assert) become optional work, not a prerequisite.
- `llama-bench-runner/measurements/qwen3.5-9b-ud-q4_k_xl/vulkan.md` keeps the three
  traces. A llama.cpp build bump is the only thing that would justify reopening this,
  and it reopens as a new decision rather than an edit to this one.
