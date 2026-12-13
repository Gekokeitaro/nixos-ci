# AGENTS.md — llamaswap-lxc

Context guide for LLM agents working on the `llamaswap-lxc` host.

## Purpose

Serves local LLM models via llama-swap + llama-cpp with GPU acceleration.
`configuration.nix` is parameterized by `specialArgs` to produce two flake
outputs: `nixos-llamaswap-vulkan` and `nixos-llamaswap-rocm`; the GPU
environment, the bench runner's pin and the benchapi service live in
`modules/{gpu,bench-runner,benchapi}.nix`.

## Services & ports

| Service | Port | Notes |
|---|---|---|
| llama-swap | 8080 | OpenAI-compatible API, `listenAddress = 0.0.0.0`; ROCm host address in [INFRA.md](../../INFRA.md) |
| ctx-ceiling / rss-ladder | 8099 | the benchmark scripts, only while one of them runs; a swapped-in `llama-server` gets its own dynamic port and is named by `/running`'s `proxy` |

### Reading llama-swap's state

- **`/running` is the occupancy signal; `/health` is not.** `health` answers `OK` with every
  model unloaded, and `/metrics` carries no per-model line. `{"running":[]}` is the only
  cheap, verified "nothing is loaded".
- **`ttl: 600` on each entry means loaded is not in use:** a model stays resident up to ten
  minutes after its last request, so a job that needs the GPU to itself waits for `ttl` or
  checks `/running` again, it does not read a non-empty list as a request in flight.
- **A frozen slot is a server fault, not a gateway fault.** `/running` can still read `ready`
  while the slot sits in prefill (`n_prompt_tokens_processed` stopped, `n_decoded 0`, GPU held at
  100 %) and the gateway expires every queued request at its 30 s `maxWaitMs`. `GET /unload`
  clears it and the next request measures: check the slot before blaming OmniRoute
  (`llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-08.md`).
- **`GET /unload` is a state change**, not a probe: it unloads every model and answers `OK`.
  Never call it to ask whether something is loaded.
- **`POST /api/models/unload/<model_id>` unloads one model** (llama-swap v268; URL-encode the
  spaces and keep the `:role` suffix, which is a preset of its own). It kills that `llama-server`
  and nothing else: the container, ROCm and the GPU survive, and the next request reloads the GGUF.
- **Slot actions are off.** `GET /slots` needs no flag (it can be disabled with `--no-slots`), but
  `POST /slots/<id>?action=erase` requires `--slot-save-path`, which `deviceArgs` does not set, so
  the server answers `does not support slots action`. Adding the flag is a deploy, not a reload.
- **`sudo` is `NOPASSWD: ALL`** for the host user. Anything that runs a command on this host
  — a service, a webhook, an agent — executes it as root, so the command has to come from a
  declared list and never from a string assembled at call time.

## Deployment

- Both hosts deploy from one workflow, `.forgejo/workflows/deploy-llamaswap.yml`.
- `nixos-llamaswap-rocm` is deployed automatically from `main` by the Forgejo
  workflow on `nixos-ci`. Pushing to `main` runs `nixos-rebuild switch`.
- The `llamaswap-rocm` branch runs `nixos-rebuild test`: it activates the
  configuration in the running system without making it the boot default, so a
  reboot reverts it.
- `nixos-llamaswap-vulkan` is the comparison bench and **never deploys on a
  push**: dispatch the workflow with `target: vulkan`, or `target: both` to bring
  it up to the generation ROCm just got (ROCm first, and Vulkan only if ROCm
  succeeded). Dispatch from **Forgejo** — the runner lives on `nixos-ci`, so a
  dispatch on the GitHub mirror queues with nowhere to run. Applying it by hand is
  still possible and is the bootstrap the deploy key needs.
- A dispatch fails while a measurement is alive on its target host, on either
  host, instead of restarting llama-swap under it. n8n's dispatch of `target:
  rocm` therefore waits for a battery to end; only a push can still cut one.

## Dependencies

- GPU on the Proxmox host, passed through via `/dev/dri` (see Constraints).
- GGUF models mounted at `/models/` (outside Nix, on Proxmox host). **The container can only read
  it**: the tree is owned `nobody:nogroup` and no user of the LXC can write it, so creating, moving,
  renaming or deleting a GGUF is done by the user on the Proxmox host, never over SSH into this
  container. An agent reads the mount (`ls`, `test -f`) and edits `cmd` paths in Git; a file that
  has to move is moved by the user first and repointed here after. The layout is one directory per
  publisher and model, plus `_shared/` for a file more than one entry loads; loose GGUFs at the top
  level that no model file cites are deliberate inventory for later trials, not garbage — do not
  delete them.
- `packages/llama-cpp` — parameterized override; every mutable value lives in
  `packages/llama-cpp/versions.nix`, and the build metadata is derived from it.
- `utils/update-llama-cpp.nix` — script exposed as `nix run .#update-llama-cpp`;
  queries GitHub for latest llama.cpp release and rewrites
  `packages/llama-cpp/versions.nix` whole.

## Secrets

No sops-nix configuration. GPU/cache paths are not secret.

## Special config

- `specialArgs`: `isLlamacppRocm` (bool) and `hostName` are passed from
  `flake.nix`; default `isLlamacppRocm ? false`.
- `llamaCpp = import ./packages/llama-cpp {inherit pkgs isLlamacppRocm;}`.
- `llama-server-delayed`: wrapper script adds `sleep 2` before exec to avoid
  DeviceLost errors on model swap (GPU needs time to clear state).
- A model id is unique across `models/`: a duplicate aborts evaluation.
- A model file opens with `{llama-server, modelLib}:`; `llama-server` is the
  delayed wrapper and `modelLib` the fragment library, imported once in
  `models/default.nix`. The shape:
  [`skills/model-files/references/module-shape.md`](../../skills/model-files/references/module-shape.md).
- A speculative preset is a second attribute in the same file (`"… MTP"`),
  sharing the base `cmd` and `filters` through a `let`, not by repeating them.
- Vulkan profile: `AMD_VULKAN_ICD=RADV`, `vulkan-loader`, `hardware.graphics.extraPackages`.
- ROCm profile: `rocmPackages.clr{,.icd}`, `HSA_OVERRIDE_GFX_VERSION=10.3.0`.
- Both: `GGML_VK_MAX_NODES_PER_SUBMIT=1`, `GGML_CUDA_ENABLE_UNIFIED_MEMORY=1`.
- `MESA_SHADER_CACHE_DIR` / `XDG_CACHE_HOME` → `/var/cache/llama-swap` for the
  llama-swap systemd service.
- **The child's output is in no log.** llama-swap 268 swallows `llama-server`'s stdout: its
  `-help` carries no log-level flag, no per-model log file exists, and a whole burst leaves
  **zero** `srv`/`slot` lines in the journal. The only live view is
  `curl -Ns http://127.0.0.1:8080/logs/stream/upstream`, which replays a short buffer (about
  10 KB) and then streams — so redirect it to a file **before** the event to be read, with
  `setsid nohup curl -Ns … > ~/llama-upstream-<date>.log 2>&1 &`. Measured 2026-11-20 over
  6 h 11 of CORE: 20,842 lines, 2.4 MB, no error line, and every abnormal ending was
  `W srv stop: cancel task` plus `slot release`. **A cancel is not a server failure**: it is
  llama-swap cancelling the upstream after its client side went away, so it points above
  llama-swap — OmniRoute, or the `pi`↔OmniRoute leg. Raising `logLevel` belongs there.
- User `nixos-llamaswap-vulkan` or `nixos-llamaswap-rocm` (per `hostName`)
  with `extraGroups = ["wheel" "render" "video"]`.

## Constraints

- Unprivileged LXC: GPU access requires Proxmox passthrough
  (`lxc.cgroup2.devices.allow: c 226:* rwm` + `/dev/dri` bind mount).
- Fixed GPU target: `gfx1035` (AMD 680M). Change `targetGPU` in
  `packages/llama-cpp/default.nix` for a different GPU.
- On slow iGPUs, `lockup_timeout` may need raising on the Proxmox host
  (see README). Outside Nix scope.
- **The carve-out is 4 GiB and the BIOS cannot raise it (2026-11-26).** The GEEKOM A6
  firmware (BIOS 2.39, 2025-04) has `UMA Frame Buffer Size` set to 16G by hand, and the
  kernel still reports `amdgpu … VRAM: 4096M … BAR=4096M`: the option is decorative
  without `Above 4G Decoding` / `Re-Size BAR`, and neither toggle exists in that BIOS. So
  4 GiB is the only GPU-pinned memory this host has, and everything above it is mapped
  through the **GTT** (16 GiB; the container reports 18 GiB of RAM). **That GTT is the real ceiling**: the
  27B sessions peak at 15.5-16.8 GiB, over it, and `dmesg` answers with
  `[gfxhub] page fault … UTCL2 … RW: 0x1` from `llama-server`, which kills the process
  (`signal: aborted`) and cuts the stream mid-write — the harness records that as
  `ERR_API`. Raise the window with `amdgpu.gttsize=16384 ttm.pages_limit=4194304` on the
  Proxmox kernel (`pages_limit` is in 4 KiB pages), or keep the model inside 16 GiB.
- **Each backend reports a different total, and neither is the container (2026-11-27).**
  On the ROCm host `ROCm0` reports the GTT alone (16384 MiB); on the Vulkan host
  `Vulkan0` reports **VRAM + GTT = 20480 MiB** (`mem_info_vram_total` 4096 plus
  `mem_info_gtt_total` 16384), while the container's cgroup is 18 GiB. The 2 GiB
  difference is headroom the backend believes it has and the cgroup will not grant:
  a Vulkan configuration that fits its own budget can still be OOM-killed. Read the
  ceiling from the container, never from the device total.
- **Both containers share one `/dev/dri`, so a Vulkan experiment is a serving outage of unknown
  length.** A wedged Vulkan device degrades the ROCm host minutes later, with `llama-swap` still
  up and the GPU answering at a fraction of its `tg64` baseline
  (`llama-bench-runner/measurements/qwen3.5-9b-ud-q4_k_xl/vulkan.md`). Schedule a Vulkan
  measurement as one.
- **`GGML_VK_MAX_NODES_PER_SUBMIT=1` is Vulkan-only and has no evidence behind it.** The variable
  is read in `ggml-vulkan.cpp` and nowhere in the ROCm path, so on `nixos-llamaswap-rocm` it does
  nothing; the 2026-11-27 claim that it prevents a device loss was refuted on 2026-11-29, and it
  costs generation speed with no gain. It stays only because nothing serves on Vulkan — never
  cite it as protection.
- `hostName` specialArg is mandatory - the module has no default.

## Modification guide

Adding or archiving a model has prerequisites and gotchas: see
[`skills/model-files/SKILL.md`](../../skills/model-files/SKILL.md).

### Updating llama-cpp

```bash
nix run .#update-llama-cpp
```

`packages/llama-cpp/versions.nix` holds the only mutable values, and this
updater is its only writer: it replaces the file whole and restores the previous
copy if any step fails. A major bump can break on `npmRoot`, pinned explicitly in
`default.nix` — the UI moved from `tools/ui` to `ui/apps/chat` in v1.1.0 — so
the `pathExists` assert fires before the build does. After every deploy, compare
`/props`'s `build_info` with the pin — it must read `<buildNumber>-<7 of rev>`,
so `b12774-1715275` for v1.1.0. It needs a machine with `nix` installed, because
it evaluates `pkg.npmDeps`.

### Updating the benchmark scripts

```bash
nix run .#update-llama-bench-runner
```

It reads `refs/heads/main` of `llama-bench-runner`, prefetches the hash and
rewrites `llamaBenchRunner`'s `rev` and `hash` in `configuration.nix`. The deploy
workflow runs it on every push, so a manual bump is only needed when working
outside CI. It is idempotent: when the pin already matches the remote it exits
without prefetching, and a network failure leaves the committed pin in place.

## Sampling and filters

Sampling is set in two places, and they are not interchangeable:

- **`cmd` in the model file** — server flags (`--temp`, `--top-k`,
  `--samplers`…): the default for every request that model serves. The parts two
  models share come from `models/lib/default.nix` (`deviceArgs`, `memDefault`,
  `dryArgs`), never from a copy in each file.
- **`filters.setParamsByID`** — request parameters for one variant
  (`dry_multiplier`, `reasoning_budget`…), applied when the client id carries the
  suffix.

Nothing here can tune sampling by measuring speed: `llama-bench` has no sampler
flags, so a battery sees t/s and VRAM only. Whether a sampling change is good is
a question about output quality, judged outside this host.

The chain (its default and override order), what each sampler does, the
penalties, DRY, the reasoning budget and the speculative flags:
[`skills/sampling/SKILL.md`](../../skills/sampling/SKILL.md). What is still open
on this host is in [`TASKS.md`](../../TASKS.md).

## Skills

Owned by this repository, in `skills/<id>/SKILL.md` with the long detail in
`references/` beside it. The workspace root lists `nixos-ci/skills` in
`opencode.json`, so OpenCode discovers them.

| Skill | Use when | Owns |
|---|---|---|
| `model-files` | adding, renaming or archiving a model under `models/` | the file signature, the `git add` flakes require, `/models/`, the speculative preset attribute, archiving, the add-model checklist |
| `sampling` | changing the sampler chain or the filters of a model | the two places, the chain order and defaults, each sampler, the penalties, DRY, the reasoning budget, the `--spec-*` flags |

Load the `caveman` skill at the start of every session (`skill` tool, id `caveman`).
