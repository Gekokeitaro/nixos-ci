# MEMORY.md — llamaswap-lxc

State of this host and what is still open. Mechanics live in
[`../../skills/sampling/SKILL.md`](../../skills/sampling/SKILL.md) and
[`../../skills/model-files/SKILL.md`](../../skills/model-files/SKILL.md); what is
deployed on the host, in [`../../MEMORY.md`](../../MEMORY.md).

Last updated: 2026-12-05.

The manual — components, ports, the commands worth typing — is [`MANUAL.html`](MANUAL.html). It
repeats what this file and [`AGENTS.md`](AGENTS.md) already say, so it will fall behind: `AGENTS.md`
is the source of truth and the manual is a reading aid.

## llama-swap's own HTTP surface, read 2026-12-05

Version **268** (`/api/version`: commit `2576af3`, build 2026-10-28T03:25:51Z), unit `llama-swap`
as `User=llama-swap`, `--listen=0.0.0.0:8080
--config=/nix/store/vy1mdx9…-llama-swap-validated-config.yaml`, started 09:23:15 UTC that day
(`MainPID` 3471). Only **8080 and 22** listen; **8099 is free** — it is the benchmark scripts'
port, never llama-swap's, and the server it starts gets its own dynamic port.

| Path | What it answered | What it is for |
|---|---|---|
| `/health` | 200 `OK` | liveness only: it says `OK` with every model unloaded |
| `/running` | `{"running":[]}` | **the occupancy signal** |
| `/v1/models`, `/models` | per id `status.value` | occupancy per model, and the alias→base map in `meta.llamaswap` |
| `/api/version` | 268, commit, build date | what is actually running |
| `/logs` | `text/plain`, the tail of llama-swap's own log | audit, e.g. `Unloading model, TTL of 600s reached` |
| `/logs/stream` | 200 `text/plain`, chunked, `X-Accel-Buffering: no` | live view; not SSE, and it replays a short buffer first |
| `/metrics` | Prometheus, 38 lines | CPU/RAM/swap/load only — **no per-model state** |
| `/ui/` | HTML, and `/` is a 302 to it | the UI |
| `/unload` | **200 `OK` to a plain `GET`** | unloads everything: a state change behind a method that reads like a query |
| `/api/models`, `/api/status`, `/props`, `/v1/props`, `/status`, `/version`, `/api/ttl`, `/api/config`, `/v1/running` | 404 | absent in 268 |

`/running` entry, from one load of the 9B Bonsai and captured verbatim: `model`, `state`
(`ready`), `cmd` (the full argv, newline-separated), `proxy` (`http://localhost:5805` — dynamic,
this is where the `llama-server` of that entry lives, not 8099), `ttl` (600), `name`,
`description`. One entry per **model**, not per alias.

States seen: `unloaded` and `loaded` — and one load flips **three** ids to `loaded` (the base and
its two aliases), so a model is loaded if any of its ids is. `loading` was never observed: the
load finished before the first poll. `ttl: 600` is on every entry (14 of them: 14 base + 50
aliases = the 64 ids `/v1/models` lists), which makes *loaded* mean "used in the last ten
minutes", not "in use". The config carries no `groups:` and no `watch:`, so no coexistence
between entries is declared and the served set only changes with a deploy. `GET /unload` with
nothing loaded answered `OK` and left the state unchanged; after a real unload, `/running` was
empty again within 4 s and the log read `process exited cleanly`.

The host user is `nixos-llamaswap-rocm` (uid 1000, groups `users`, `wheel`, `video`, `render`)
and `sudo -n -l` answers **`(ALL : ALL) SETENV: NOPASSWD: ALL`** — no password, no command list.

## Variants

- **`:dry` and `:dry-budget-*` are retired (2026-11-19).** DRY and a reasoning budget are
  correctives of a role — `modelLib.profiles.roles.supervisor // modelLib.dryParams` — not
  variants of their own: seven ids per model carried two knobs that every role already
  decides for itself. The last served ones were Spark's, and their ids are gone with this
  deploy. `modelLib.dryParams` stays as the fragment; the labels 4000/6144 do not, because a
  label existed to avoid renaming a client id that no longer exists.

## Spark X2.6 4B, served from 2026-11-19

- Deployed after its own battery: `--ctx-size 196608` (ceiling 262144 with 162 MiB of
  margin, the policy cap; 192k buys the margin back), `-b 256 -ub 128 -ctk/-ctv f16`
  (re-measured at the served thread default: pp512 411, pp4096 295 - the best pair),
  chain left to llama.cpp's default order, `--temp .6 --top-p .95 --top-k 20`.
- **No reasoning budget.** A 526 s `ERR_API` on 2026-11-19 looked like an unbounded
  thinking block and was the gateway: the same row on the same cmd answered in 122 s once
  OmniRoute was healthy. The server default (-1) stands until something measures a loop.
- The six factory roles are served (`:planner`, `:implementer`, `:reviewer`,
  `:supervisor`, `:integrator`, `:instruct`), generic from `modelLib.profiles.roles`.
  `:instruct` changed meaning here: it used to be `noThink` alone at the `cmd`'s 0.6 and
  is now the library's role, same closed thinking block at 0.7.

## Qwen3.6 35B A3B REAP 48 v2, served from 2026-11-20

- Battery and window: `-t 1 -b 2048 -ub 512 -ctk/-ctv f16` at `--ctx-size 163840`, from
  `../../../llama-bench-runner/measurements/qwen3.6-35b-a3b-reap-48-v2.md`. `-ub 512` is
  +47 % on prompt processing, `-t 1` wins on the `-p 512,4096` pair, and a 32k session
  peaks at 14207 MiB — 129 MiB inside the frame — so 163840 leaves about 1.9 GiB.
- **No MTP**: the GGUF carries none, and the loader says so (`context type MTP requested
  but model doesn't contain MTP layers`). `ngram-mod` 24:32:48 is the measured triple —
  universal, code **1.600**, prose 0.977, global 1.008 — and the `--spec-*` flags live in
  `cmd`, never in `filters`.
- The six factory roles are served from `modelLib.profiles.roles`; the legacy `agent`,
  `thinking`, `coding` and `instruct` filters are gone. **Since 2026-11-22 the bare id is
  pinned to the vendor `thinking` preset** (`6e4f369`), so it no longer runs on llama.cpp's
  defaults: that retires the 54/96 CORE of 2026-11-21 for the bare id, not for the roles.

## Sampling

- All 11 active model files use the default sampler chain. Gemma 4 12B sets the card's
  sampling values (`--temp 1 --top-p 0.95 --top-k 64`) but does not set a custom chain.
  Spark's active `cmd` also has no `--samplers` flag; its comment records the old list's removal.
- **Open: how to disable XTC.** `llama-server --help` prints `1.0 = disabled` for
  `--xtc-threshold`; the server README says anything above `0.5` disables it. XTC is
  off while `--xtc-probability` stays at 0, so nothing depends on it today.

**Confirmed on the running server, 2026-11-11:** `GET /props` of a loaded model
reports the chain given by `--samplers`, not the request default that the server
README lists for `/completion` (which omits `penalties` and `top_n_sigma`). So the
flag in the model's `cmd` is what applies.

Per-model knob values are in each model's `.nix`, where they are applied.

## Mellum 2 and Mellum 2.1 checkpoints

Both Mellum versions have separate Thinking and Instruct post-trained checkpoints; Instruct is
not a request-level `enable_thinking` toggle. It answers directly without external CoT and suits
low-latency work such as small fixes, tool loops, and subagents. Prefer Thinking for difficult
multi-step debugging, planning, and reasoning.

Only the Thinking GGUFs are currently mounted in `/models`. The two Instruct GGUFs are a
user-owned download task in `../../TASKS.md`; add model entries only after both files arrive.
Model cards: [Mellum2 Instruct](https://huggingface.co/JetBrains/Mellum2-12B-A2.5B-Instruct)
and [Mellum2.1 Instruct](https://huggingface.co/JetBrains/Mellum2.1-12B-A2.5B-Instruct).

## Context

- **`--ctx-size` starts at 32k** and is the most important parameter of the host:
  the context is the product of the agentic use case, so you always start there, and
  you can raise it only while total VRAM stays within the 16 GB ceiling (model plus
  KV plus overhead).
- **Samplers per family are the starting point, not a source of truth.** The values
  for each family come from the model card on Hugging Face, and the first token of
  the file name is the publisher's account (`DavidAU`, `Unsloth`, `JetBrains`, …),
  which is the convention for building the `.nix`. Performance depends on the
  hardware and the llama.cpp version, so the family values are a starting point to
  tune, not a fixed truth.

## Vulkan profile

- `nixos-llamaswap-vulkan` runs the same pin as ROCm (`b12774-1715275`) and was measured
  against it on one GGUF in 2026-11-27/29
  (`../../../llama-bench-runner/measurements/qwen3.5-9b-ud-q4_k_xl/vulkan.md`). **It is a
  bench and never a serving fallback** (`../../docs/adr/0006`): it deploys only on dispatch,
  no model is served on it, and no model enters the park because it needs Vulkan.
- **Both containers share one `/dev/dri`.** A wedged Vulkan device degrades the serving host
  too: measured 2026-11-29, minutes after the `-lm mmap` arm, ROCm answered `tg64` 1.85 and
  `pp16` 25.98 against ~11.6 and ~87 with `llama-swap` still up. A Vulkan experiment is a
  serving outage of unknown length, so it is scheduled as one.
- **The Vulkan build is at its compile-time ceiling.** nixpkgs sets `GGML_VULKAN=ON`
  and puts `shaderc` in `nativeBuildInputs`, so the shaders are compiled at build
  time (`find_package(Vulkan COMPONENTS glslc REQUIRED)`). Every fast shader variant
  — integer dot, coopmat, coopmat2, bf16, fp4/e2m1, e4m3 — is **auto-detected** by
  testing glslc; none is a switch. The device line proves what got in:
  `fp16: dot2 bf16: 0 fp4: 0 int dot: 1 matrix cores: none`. What is missing is
  RDNA2 hardware, not a flag. The only Vulkan cmake options that exist are debug
  ones (`GGML_VULKAN_CHECK_RESULTS`, `_DEBUG`, `_MEMORY_DEBUG`, `_SHADER_DEBUG_INFO`,
  `_VALIDATE`, `_RUN_TESTS`) and all of them make it slower.
- **`GGML_VK_MAX_NODES_PER_SUBMIT=1` is still set and no longer has evidence behind it.**
  The 2026-11-27 claim that the cap earns its keep — one run without it lost the device —
  was refuted on 2026-11-29: the battery **with** the cap lost the device at the same row,
  and the cap cost about 6 % of `tg128` (10.41-10.47 against 11.06-11.16). It stays because
  nothing serves on Vulkan; do not cite it as protection.
- **It is a Vulkan-only knob**, despite the comment in `configuration.nix` calling it
  "shared": the variable is read in `ggml-vulkan.cpp` and nowhere in the ROCm path, so
  on `nixos-llamaswap-rocm` it does nothing.
- **The fault class is this host's, not the model's**, and it has two surfaces. Read page
  faults (`PERMISSION_FAULTS: 0x3`, `RW: 0x0`) from UTCL2/TCP, then `ring comp_1.1.0
  timeout`, `Ring comp_1.1.0 reset failed`, a full `MODE2 reset` that reports `device
  wedged, but recovered through reset` and finally `Failed to initialize parser -125!`.
  Under `-lm mmap` the kernel instead reports `GPUVM fault`, `CLIENT_ID: (SQC (data))`,
  `PERMISSION_FAULTS: 3`, `RW: 0` before RADV cancels the context. Either way the GPU then
  answers with nominal clocks (`*2200 MHz`, idle) at ~0.4× of its `tg64` baseline:
  **power-cycle the Proxmox host**, a container restart will not do it.
- `-DGGML_CUDA_FA_ALL_QUANTS=ON` is passed on both hosts and is a CUDA/HIP-only
  option: inert on Vulkan, and it should be conditional.
- The backend reports **20480 MiB** of device memory because it sums the 4 GiB
  carve-out and the 16 GiB GTT; the container is 18 GiB, so it believes in 2 GiB it
  will not get. Read the ceiling from the cgroup.

## Memory budget

Measured on `Unsloth-Qwen3.5-9B` at llama.cpp 0.9.0, one slot, 16k of context:

| Setting | Cost |
|---|---|
| `--ctx-checkpoints` default 32 | ~1.4 GiB, plateauing after ~28 checkpoints |
| `--ctx-checkpoints 4` | ~70 MiB |
| `--ctx-checkpoints 0` | nothing |
| `--cache-ram 0` vs default | ~100 MiB less at the same depth |

A checkpoint costs about 3 MiB per 1k of context, so a longer `--ctx-size`
makes each one bigger and fills the same ~1.4 GiB ceiling sooner: at 16k the
climb is ~51 MiB per request and plateaus at turn 28, at 32k it is ~103 MiB and
plateaus at turn 14. The retained budget does not grow with the context; the
number of checkpoints kept shrinks.

Context checkpoints are the largest pure overhead found: they only save
re-processing when the prompt cache misses, and the default keeps 32 per slot.
Six files carry `--cache-ram 512 --ctx-checkpoints 4`, three run
`--cache-ram 0` instead, and seven carry neither flag: those seven are the first
thing to check when a model is short on memory.

`--ctx-size` is not the knob to cut: it is what the agentic use case needs. Bound
everything else first, then experiment upward while the process stays under the
16 GiB soft limit (20 GiB of RAM is the hard wall and OOMs the container).

## The reference model's seven ids

`models/Unsloth-Qwen3.5-9B-UD-Q4_K_XL.nix` serves one entry and one `cmd` under seven
client ids: the bare `Unsloth Qwen3.5 9B UD Q4_K_XL`, which is the measured default
and the control of 2026-11-18, plus `:planner`, `:implementer`, `:reviewer`,
`:supervisor`, `:integrator` and `:instruct`. The six roles are request-level values
(`modelLib.profiles.roles`), so moving between two of the seven reloads nothing; the
trait or axis each role carries, and why, is commented in `models/lib/default.nix`.
`instruct` is the only one that closes the thinking block, through
`chat_template_kwargs.enable_thinking = false`. It is a general variant, not a factory
stage: its proposed suite — extraction, triage and edition tests plus `annex`, judged on
hits and median seconds per turn — lives as pending item 1 in `ai-tests/MEMORY.md`.

**`enable_thinking` as a request parameter: exercised, not read back in this file.** It is
documented in llama.cpp 1.0.0 and three model files already carry the `noThink`
filter. The `:instruct` runs record `enable_thinking=false` in their `batches.tsv`
(`../../ai-tests/TASKS.md`), and the closing gate — one request showing the block really
closed — is that note; a later run keeps the trace beside it. If the block ever stays open,
the fallback is a `cmd` flag, which would mean a second entry.

Refresh `pi`'s catalog (`pi update --models`, `/omni sync`) before any run: an id
absent from the snapshot cannot be addressed, and the snapshot expires after 60
minutes. Refining the roles one at a time is session 8b of the workspace `PLAN.md`.

## The reference model's preset: deployed and gated

- The host serves `Unsloth Qwen3.5 9B UD Q4_K_XL` with one MTP implementation:
  `--spec-type draft-mtp,ngram-mod --spec-draft-n-max 1
  --spec-ngram-mod-n-match 24 --spec-ngram-mod-n-min 32 --spec-ngram-mod-n-max 64`,
  and `--ctx-size 163840` — a multiple of 32k, chosen for margin (see below).
- **Deployed and gated 2026-11-18.** The gate CORE `-k 3` gave 27 `OK` / 44 `FAIL` /
  4 `TIMEOUT` against the control's 28 / 39 / 8 (median 102 s against 105 s): inside the
  tie band, no test the control passed went to zero, `t03` and `t10` newly pass.
- **Why 160k and not 192k.** The measured ceiling is 217088 with `mtp n-max 2` and
  196608 with the candidate, but under `spec-bench` load the candidate peaks at
  14292 MiB against an allowance of 14336 at 192k: 44 MiB, which is luck, not margin.
  160k buys about a gigabyte back for a 17 % narrower window.
- The fixed chat template no longer comes from the `/models/templates/` checkout:
  a pinned `fetchurl` of the same bytes (28,234 B, same sha256) takes its place.
  That changes no behaviour, so it needs no CORE of its own.

## Inkling 2 Mini GSQ: serving chat, `/completion` hangs (2026-12-05)

- **It loads and serves, and the re-download is sound.** The entry answered
  `/v1/chat/completions` in 12.24 s on 2026-12-05, with the GGUF complete at
  11,425,259,648 B, mtime 08:48:41 UTC. The earlier suspicion that a bad file wedges the
  GPU still sets the rule: measure `tg64` on a known-good model first, because a truncated
  GGUF drops the host to slow mode, which a shutdown recovers, not a restart. That pass
  read `tg64` 24.19 before and 24.26 after, so nothing was wedged
  (`../../llama-bench-runner/measurements/validation-2026-12-05.md`).
- **The served KV pair hangs a non-cached `/completion`.** With
  `-ctk q8_0 -ctv q8_0 --cache-ram 512 --ctx-checkpoints 4`, a `/completion` carrying
  `"cache_prompt": false` and a 4,260-character prompt never answered (150 s and 90 s
  timeouts), while a one-token prompt returned in 0.5 s. `/running` kept reading `ready`;
  `/unload` stopped it and left no `llama-server`. `/v1/chat/completions` is unaffected,
  which is why `pi` works. This is the fault the 2026-12-04 sweep recorded, reproduced
  against the served entry; the entry's fix is open in `../../TASKS.md` item 13.
- `models/ISTA-DASLab-Inkling-2-Mini-GSQ-RCO-IQ3_S.nix` cites
  `/models/ista-daslab-inkling-2-mini/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf`, the completed file. The
  directory also holds `Inkling-2-Mini-GSQ-RCO-IQ3_XXS.gguf` (10.6 GB), and
  `unsloth-inkling-2-mini/` carries the `UD-IQ3_XXS` (11.6 GB); the entry serves the IQ3_S
  (`../../TASKS.md`, the urgent path task). A truncated GGUF is what wedges the GPU, and a size
  that stops moving is the only evidence of completeness the directory can give.
- The rest of its state is unchanged: no speculative path deployed, its ngram family unswept, and its
  KV decision taken at 32768 (`../../TASKS.md` item 13).

## Open: spec type

- `ngram-mod` costs +59 MiB loaded and +123 MiB generating, constant to 49k of
  context: not a memory problem. The ban is lifted (see
  [`speculative-decoding.md`](../../skills/sampling/references/speculative-decoding.md));
  what is still unmeasured is its speedup in an agentic session, which belongs to
  a speculative-decoding benchmark.
- Four entries carry it: `Prism-ML-Ternary-Bonsai-2-9B` (`ngram-mod`),
  `Unsloth-gemma-4-E4B` (`ngram-mod,draft-mtp`), the 35B (`ngram-mod`) and the reference
  (`draft-mtp,ngram-mod`). A fifth, `Prism-ML-Ternary-Bonsai-2.5-27B`, joins them when its
  local preset is pushed: `48:8:64`, 4.235x against `none` — that entry needed the full
  45-arm grid, its four-arm shortcut read only 3.108x. The combo pays the MTP stack
  (~608 MiB) and is correct: on novel text ngram has no match and MTP drafts.

## Open: degeneration, and how far it can be undone (2026-12-07)

- **What it looks like.** The model stops producing language and emits filler: `unused49`, runs of
  `/////`, `????`. Detection is not this host's: `pi-loop-police` on `nixos-pi-agent` aborts the
  stream, trims the repetition and injects a recovery message; `ai-tests/battery/loops.js` classes
  the row `blocked`.
- **A second shape, measured 2026-12-10 (Gemma 4 12B).** A factory `implement` phase on
  `Unsloth Gemma 4 12B QAT UD Q4_K_XL:implementer` produced **no filler**: one turn ran to 9,841
  decoded tokens and climbing (`n_remain 6543` of `max_tokens 16384`, ~7 t/s) with no tool call,
  `pi-loop-police` stayed silent (the text was not repetitive) and `loops.js` read `unclear` — pi
  flushes a turn only when it closes, and the phase's 1800 s cap cut it first (exit 124, empty
  `work/`, no handoff). So the Gemma family's failure is a **single max-token thinking turn**; the
  brake is the phase cap and the evidence is the slot (`is_processing`, `n_decoded`), not the
  session. Run `20261210T193433Z-bf00af`; the detection gap is an `ai-tests/TASKS.md` item.
- **Probe 2026-12-10 20:42 (maxTokens 4096, reverted).** The cap closed the turn and pi flushed a
  **12,106-char thinking block**: it read the clone (already on the merged `task/3`) and analysed
  the ghost that was already there for thousands of tokens, ending mid-sentence. pi treats the
  truncation as fatal (`Response was truncated: the model reached its output token limit`, exit 1),
  so the phase failed with no handoff: the cap captures the thought but is not a serving setting.
  Run `20261210T204240Z-41231c`, session `2026-12-10T20-42-43-634Z_task-3-implement-…jsonl`.
- **Three causes, and only two are recoverable without a redeploy.** (a) the garbage is in the
  client's history and every request re-reads it — fixed in the client; (b) the slot's KV cache or
  a restored checkpoint is dirty — fixed on the server; (c) the GGUF or the backend produces garbage
  while the weights are fine — nothing fixes it, and it reproduces after a reload.
- **The levers, cheapest first.** `cache_prompt: false` in the request body bypasses the cached
  prefix. `POST /api/models/unload/<model_id>` kills one `llama-server` and the next request reloads
  it: no container restart, no ROCm redeploy, no GPU reset (the 2 s sleep in
  `llama-server-delayed` exists for the DeviceLost that a swap can raise).
  `POST /slots/0?action=erase` would be cheaper still but is unavailable (`--slot-save-path` unset).
- **Open: which cause it is here.** No pass has been run yet. The discriminator is one real case
  replayed four ways — same prompt with `cache_prompt: false`, then after a slot erase, then after
  an unload, then a trivial prompt at `temp 0` — and the first step that stops producing filler
  names the cause. Until it exists, no recovery is worth automating: the harness already unloads
  after a `TIMEOUT` (`UNLOAD_URL`, a global `GET /unload`), and nothing unloads on degeneration.
  Nothing blocks it: the host serves `v1.1.0` with guards 24.99–25.44 (the section below).

## Slow mode on the GPU — 2026-12-07, resolved: it was the build

- What happened on 2026-12-07: `tg64` fell from a 25.40 baseline to **4.31 t/s
  (0.17×)** during the Bonsai 9B verification. First the base battery's health probe
  aborted (SIGABRT 134 at 15:48, its stderr discarded by `q()`), then `spec-bench.sh`
  fired its own guard at 16:29 before `ngram_nmatch12_nmin48_nmax64`. The same probe
  an hour later, with no process running, read 4.31 again: persistent, not a load
  effect.
- No kernel trace is obtainable: `dmesg` answers `Operation not permitted` for
  sudo inside the LXC, and `journalctl -k` answers `-- No entries --`.
- **Resolved 2026-12-07: it was the build, not the load.** A power-off and unplug restored
  `tg64`; the same verification then died twice more on llama.cpp `v1.1.1` — page-fault clusters
  and a KFD ring hang, each ending in a `MODE2` reset — while `v1.1.0` completed 45/45 arms with
  guards 24.99–25.44 and no reset. The pin is back to `v1.1.0` (`b12774`, `../../docs/adr/0011`),
  so from now a reset reads as a build problem before it reads as heat or memory.
- The rule stands for any future reset: **powered off completely and unplugged** before an
  instrument runs again, and nothing measured below ~25 t/s is quoted.
- Evidence: `../../../llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-07.md`.
