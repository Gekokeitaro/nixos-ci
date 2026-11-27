# TASKS.md — nixos-ci

Open work of this repository. A task is deleted when it lands; what it taught
moves to the file that owns it.

## Pending

0. **The Vulkan profile is the fallback this host may need, and it is unstable.**
   `nixos-llamaswap-vulkan` exists and is applied by hand (it is the second flake output of the
   same `configuration.nix`), so switching the model host to Vulkan is a decision, not a rebuild.
   The reason to keep it on the table: at least one family we want to serve **aborts on ROCm with
   our GPU class** — PrismML's ternary Bonsai says so in its own `KNOWN_ISSUES.md` (*“ROCm/HIP aborts
   on consumer RDNA2 GPUs (for example gfx1030)”*, status open, no HIP workaround, *try the Vulkan
   build*), and this host is `gfx1035` presented as `gfx1030`. The reason not to switch today: the
   Vulkan profile has been the unstable one, and nothing here has measured it since the
   llama.cpp 1.0.0 batteries. **What changed is that the workspace can now attack that**: the
   battery, `spec-bench`, the context grid, the health gate (`tg` against a per-GGUF baseline) and
   the `dmesg` page-fault signature all exist, so instability can be measured instead of argued
   about. Task: one GGUF (the reference 9B, whose ROCm numbers are the yardstick), the same battery
   on both profiles, the same health gate, and a fault/tg64 table over a multi-hour run. Only then
   is a model with no ROCm path — Bonsai, or anything else that aborts — served on Vulkan.
   **Started 2026-11-27.** The ROCm half is closed: 147 rows, 15/15 steps, `tg64` 11.62-11.72 over
   2 h 08 (`llama-bench-runner/measurements/qwen3.5-9b-ud-q4_k_xl/base.md`). The Vulkan half was
   launched at 12:48:51 UTC on the same GGUF and the same build (`b12774-1715275`), detached, ETA
   ~15:00; partial results in `…/vulkan.md`. **Verdict, 2026-11-27 13:51:46:** Vulkan
   **lost the device** after 63 minutes and 70 of 147 rows. `vk::DeviceLostError` from
   `llama-bench`, and on the Proxmox host ten read page faults then `ring comp_1.1.0
   timeout` → failed per-ring reset → full MODE2 reset → `device wedged, but recovered
   through reset` → `Failed to initialize parser -125!`. The GPU then reads nominal
   clocks at 44 % of its `tg64` baseline until a **host power cycle**. It was the
   **uncapped** path (`GGML_VK_MAX_NODES_PER_SUBMIT` is service-scoped and the battery
   does not inherit it) and it followed the `-b 4096` rows that peaked 11 094 MiB. ROCm
   ran the same battery for 2 h 08 with every gate between 11.62 and 11.72. So the
   profile is **worse than ROCm under this workload, not merely slower**: ~4 % less tg,
   ~600 MiB more peak, and a driver failure ROCm never produced. Next arms, in order:
   the battery with the cap at 1, the uncapped arm with `GGML_VK_SERIALIZE_SUBMISSIONS=1`,
   and `-lm mmap` on the `-b 4096` steps (upstream issue #27360 reports this exact GPU
   fixed by `--load-mode mmap`). The upstream issue table and URLs are in `vulkan.md`.

0. **Roles for the parity run, prepared 2026-11-23 (pending deploy).** The six roles from
   `modelLib.profiles.roles` are now declared on `Unsloth-gemma-4-12B-…` (replacing its
   instruct-only filter), `Unsloth-gemma-4-E4B-…`, `DavidAU-Qwen3.8-27B-…` and
   `Ukisai-Swift-1.5-Qwen3.8-27B-…` (the last keeps its bare id on `profiles.thinking` with
   presence 0). Their bare ids keep the sampling their `cmd` carries. Sampler research for the
   family, 2026-11-23: Qwen3.8 card `1.0/0.95/20` thinking and `0.7/0.80/20` instruct; DavidAU
   tester settings `temp .5-1, top_k 64, min_p .05, top_p .95` and tools at `.6-.7`; Gemma 4 card
   `1.0/0.95/64` (four independent sources). The roles still use the library's geometry until
   session 8b tunes them per model.
1. Normalize `hosts/nixos-pi-agent/config/`. In `models.json`, `baseUrl` has a
   double slash (`...:20128//v1`), the API key is in clear text, and every
   `contextWindow` (262144, or 131072 for the 27B) is larger than the
   `--ctx-size` the model file serves (163840 for the reference, 32768 for
   Gemma 4 12B and the 27B). `OmniCoder-9B Q5_K_M DFlash` has no live entry at
   all: its file is in `models/archived/`. In `settings.json`, `defaultModel` is
   `gpt-oss-20b-NEO-IQ4_NL`, which appears in no model list.
2. Point the n8n runner at the task broker. `N8N_RUNNERS_TASK_BROKER_URI` in
   `hosts/nixos-n8n-runner/configuration.nix` uses `5678`, which is n8n's own
   HTTP port; the task broker listens on `5679`, and `hosts/nixos-n8n` publishes
   both.
3. Decide what to do with `hosts/pihole-lxc/`: it exists but has no output in
   `flake.nix` and no documentation of its own.
4. Apply `nixos-ci` by hand. The tree already puts `nix` in the `path` of
   `forgejo-runner-ci` (`hosts/nixos-ci/modules/forgejo-runner.nix`); until that
   reaches the host, the workflow prepends `/run/current-system/sw/bin`, and
   that prepend can be removed after the host's `nixos-rebuild switch`.
5. **The 35B is served and its roles are baselined.** `--ctx-size 163840` (ceiling 196608, re-measured
   with the spec inside: 13681 MiB, 655 MiB of margin), `-t 1`, `-b 2048 -ub 512`, **ngram-mod
   24:32:48 universal**, the six roles with budgets and the forced message, and a bare id pinned to
   the vendor `thinking` preset since 2026-11-22 (`6e4f369`). No MTP: the GGUF carries none.
   CORE `k=3`: **54/96** — `supervisor` 23/30, `integrator` 4/6, `cross` 9/12, `planner`
   4/12, `implementer` 11/30, `reviewer` 3/6 (`ai-tests/measurements/qwen3.6-35b-a3b-reap-48-v2.md`).
   **Closed 2026-11-22: `cross` reads 12/12 → 9/12 → 11/12 → 11/12 and the last two are the
   same 12 rows under the same no-filter config, so the wobble was repetition noise on `t07`,
   not the sampler.** The pinned `thinking` id ties at 11/12. That 54/96 was taken on the
   **no-filter** bare id, so the six role rows stand and the bare id owes a fresh CORE; nothing
   else is owed on it.
6. **`reasoning_effort` is a lever, and it travels from the client (decided 2026-11-20).** It
   exists only where the GGUF template implements it: the 27B base quants and two served 27B
   entries (`Ukisai Swift 1.5`, `Ternary Bonsai 2 27B`) declare `{xhigh, medium, low}` and
   Spark `{high, low}`, while the reference, the 35B and the `David AU` 27B read nothing
   (`llama-bench-runner/measurements/reasoning-effort-templates.md`). **No variant is created**:
   it is sent by `pi` (`PI_EXTRA='--thinking <tier>'`) and the factory is the place that will
   eventually send it, so nothing has to change on the host. It is **not** swept per role — it
   is offered for the tests that run into the ceiling. **Spark's `low` has been measured** —
   `0 of 9` on `t04`/`t05`/`t12` over `:implementer`, nine timeouts, so the cheap tier does not
   stop that loop and the budget remains the brake (`ai-tests/measurements/spark.md`). Open: the
   clean single-knob pair on the bare id at `high` against `low`, and the top tier on a served 27B.
7. **Apply and measure the `pi` LoRA on the Qwen3.8 27B entries (noted 2026-11-23).**
   `/models/Qwen3.8-27B-pi-lora-F16.gguf`, 318,802,304 B, sha256
   `a64f91844f19e67da500d8628bdf9383aa334e61b7ab687805802e7d272d7b67`, `adapter.type lora`,
   FFN-only tensors, `general.architecture = qwen35` — the architecture all three served 27B GGUFs
   report. Plan: add `--lora /models/Qwen3.8-27B-pi-lora-F16.gguf` to the `cmd` of
   `DavidAU-Qwen3.8-27B-TBrill-50X-…` and `Ukisai-Swift-1.5-Qwen3.8-27B-…`; the Prism ternary
   entry only after the first two show a win. Measure it as a candidate, same GGUF at scale 0
   against 1.0, CORE or the role suites against its own baseline, never mixed with another knob.
   The two-arm A/B can avoid a redeploy with `--lora-init-without-apply` plus
   `POST /upstream/<model>/lora-adapters` once that POST is proven through llama-swap. Procedure:
   `skills/model-files/references/lora-adapters.md`. **Applied 2026-11-23 at scale 1.0 in both
   entries**; the deploy is the one pending. After it: prove the POST, then measure scale 0
   against scale 1 on the same tests (the bare id has no role suite, so start with `--triage` on
   the DavidAU entry and only spend a CORE if it does not lose).
8. **Push the local commits and update n8n in the same sitting (2026-11-27).** `main` is
   **ahead of `origin/main`** and stays that way on purpose (the count is whatever `git log`
   says, not a fact worth copying): the
   merge of the two llama-swap workflows **renames the file** to
   `deploy-llamaswap.yml`, and n8n dispatches by file name
   (`POST …/actions/workflows/{workflowfilename}/dispatches`). Pushing it without touching the
   n8n node turns every dispatch into a 404. Order: `git push` → the push deploys ROCm with the
   new file → point the n8n HTTP node at
   `{{ $json.url }}/actions/workflows/deploy-llamaswap.yml/dispatches` with body
   `{"ref":"main","inputs":{"target":"rocm"}}`. Do not push while a measurement runs: the push
   deploys ROCm and restarts llama-swap. Detail and rationale: `docs/adr/0005`.
9. **Two packaging cleanups the Vulkan review found (2026-11-27).** In
   `hosts/llamaswap-lxc/packages/llama-cpp/default.nix`: `-DGGML_CUDA_FA_ALL_QUANTS=ON` is a
   CUDA/HIP-only option and is passed on the Vulkan host too — make it
   `lib.optionals isLlamacppRocm`. And add an assert that the Vulkan build actually carries
   `-DGGML_VULKAN=ON` in `oldAttrs.cmakeFlags`, the way the build-number pair is asserted, so a
   wrong `vulkanSupport` ternary fails at evaluation instead of shipping a CPU-only binary. Both
   need a rebuild and a deploy of `nixos-llamaswap-vulkan` (dispatch, `target: vulkan`).
