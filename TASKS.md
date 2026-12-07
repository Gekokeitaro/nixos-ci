# TASKS.md — nixos-ci

Open work of this repository. A task is deleted when it lands; what it taught
moves to the file that owns it.

## Pending

### Next (ordered, 2026-12-07)

1. **Verify the `nixos-pi-agent` deploy (landed 2026-12-07 18:33 UTC).** `pi` `1.7.0`, `pi-seed`,
   `pi-catalog`, `pi-agent-sync` and `coreapi` active, `loop-police.ts` in
   `/var/lib/pi-agent/.pi/agent/extensions/`, seeded harness `REVISION 2cddc43`. Acceptance still
   owed: a manual `sudo pi-run … -t t07 -k 1` and a `POST /runs` leave `runs/<slug>/run.json`
   with the same keys, and loop-police fires (`/loop-police` in a session or a
   `loop-police:detection` line).
2. **Verify the bench fixes on `nixos-llamaswap-rocm` (deployed 2026-12-07 17:43 UTC).** The
   scripts on `PATH` are `8hmkrrn…` (12 files, `result-json.sh` present) and `benchapi`'s
   `ExecStart` names the same path. Acceptance owed in a real run: a manual `bench_model.sh`
   writes `~/bench-<model>/result.json`, a dead `spec-bench.sh` arm is reported and skipped
   instead of scored, and `q()` prints the probe's stderr.
3. **Diagnose the ROCm GPU's recurring slow mode (reopened 2026-12-07 19:43 UTC).** A power-cycle
   restored `tg64` (25.14), then the Bonsai 9B spec verification fell to **4.31** after 27 arms,
   behind four `Memory access fault by GPU node-1 … Page not present or supervisor privilege`
   arms, and the Proxmox `dmesg` shows the cluster ending in **`Queue preemption failed` → GPU
   reset (MODE2) → `device wedged, but recovered through reset`**, so the 4.31 is the post-reset
   state. Not thermal (45 °C), not container memory (peak 12.5 of 18 GiB, no swap, no OOM).
   Every fault today is on `llama-cpp-v1.1.1`; the last clean 45-arm sweep of this GGUF was
   v1.1.0. **The pin is back on v1.1.0 in `versions.nix` (unpushed): push it, then the same grid
   is the A/B** — 41 clean arms condemns v1.1.1, another reset at 30–45 min condemns the device.
   No instrument until `tg64` is near 25, and no number from the cut runs is quoted
   (`../llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-07.md`).
   The rerun stays the acceptance vehicle for item 2 once the device is healthy.
4. **The remaining gates** — A2 rungs 1–3, B1/B2/B3 and the `piapi` decision — then the
   user-owned n8n credential and workflows.

**The pi run host and the n8n nodes (planned 2026-12-06).** The order is session 10 of
`../PLAN.md`; this repository owns the `pi-runner` user, `pi-cage` and `pi-run`, the `piapi`
unit and its port, the network policy on the run unit and the `ai-tests` pin.
`hosts/nixos-pi-agent/modules/` holds `pi-coding-agent/`, `pi-runner/` and `coreapi/`, and the
host runs `system-19-link` (`32s0ra6iqld6hzibs9xzxxsximybl64q-…`, switched 2026-12-06 18:30):
`pi` `1.5.2`, `pi-run`, `pi-cage` (`pi-cage pi --version` as `pi-runner` → `1.5.2`), `pi-seed`
(`active` — the `util-linux`/`flock` fix holds), `pi-catalog`, `pi-agent-sync`, the sops key at
`/var/lib/sops/age/keys.txt`, `pi-runner.slice` (`IPAddressDeny=0.0.0.0/0 ::/0`, normalized
`any`; `IPAddressAllow=192.168.18.28/32 ::1/128 127.0.0.0/8`), `coreapi` `active` on 8097
(`/var/lib/coreapi/token` 0400, written by hand) and `PI-RUNNER-OUT` absent from `iptables -S`
are all live. The seeded harness carries `REVISION`
`a6b8135f79e790dbe1ddc9a5498988c695a8299f` — fetchgit SRI and `pnpmDeps` both real — and the
first real `pi-run` (`t07`, k=1, `__G`, harness `a6b8135`) plus a real `POST /runs` to coreapi
that ended `done` in 76 s with a parsed `result` prove the whole path except the n8n side
itself. Gate A (`pi --version` over SSH) passes from the dev host.

What is still missing or open:
- **The gates and `piapi`.** Gate B1 (the slice's BPF filter, below), Gate A2 rungs 1–3 and
  Gates B2/B3 are unmeasured; `piapi` exists only if gate A2's rung 3 does not already give
  state, cancel and log. The first full CORE `k=3` through this stack is still owed.
- **`pi-run` writes one record and loads loop-police — landed and deployed (2026-12-07 18:33 UTC),
  host check owed.** Every run
  now leaves `runs/<slug>/run.json` in the `ai-tests/cmd/coreapi` `Run` shape
  (`{plan,run}`), manual or API, so the rows no longer depend on how the run was
  launched; `pi-loop-police` 1.14.1 is unpacked into the store and copied into each
  user's `~/.pi/agent/extensions/`, which `pi` discovers (the slice cannot reach npm),
  with `extensions` recorded in `meta.json`. The login user gets the same copy through
  `piCodingAgent.extensions`. Both land on the next `deploy-pi-agent` dispatch: verify a manual `sudo pi-run`
  and a `POST /runs` leave the same `run.json` keys, and that a loop is caught with the
  extension loaded (`/loop-police` in a session, or a `loop-police:detection` line in a
  run's log).
- **The n8n side is user-owned:** the credential and the workflows for both run APIs —
  `coreapi`'s are `../ai-tests/TASKS.md` items 11–12, benchapi's are
  `../llama-bench-runner/TASKS.md` items 9–10 — and whether benchapi's 8098 opens to `.24`
  (`-benchapi-url` is unset on `coreapi` while that reachability is an open decision).
- **Two n8n defects found while reading for it:** `N8N_RUNNERS_TASK_BROKER_URI` still points at
  `5678` (item 2), and `hosts/nixos-n8n-runner/secrets/auth-env.yaml` decrypts to a YAML line
  (`n8n_runner_auth_token: …`) fed to `environmentFiles`, which needs `KEY=value` and the name
  `N8N_RUNNERS_AUTH_TOKEN` — the runner image does not accept a `_FILE` suffix either, so the
  runners have no token from either side until both are fixed. Both OCI images are `:stable` on
  two different hosts, while n8n requires the runner image to match the main one.

**Gate B1 is unmeasured, and the sandbox now rests on it (2026-12-06).** The network policy is
`IPAddressDeny=any` on `pi-runner.slice`; the `iptables` chain, the
`pi-fence-check` verifier and the `ERR` trap are gone, after three bugs — two in review and one
that stopped a deploy. Unproven until the probe runs on the host: that this LXC lets systemd attach
the cgroup filter at all, and — measured, not assumed — that a `sudo -u pi-runner` outside the slice
still reaches the LAN and that the gateway is open on every port rather than 20128 alone.
Two findings of the next step, from the same review: `pi-runner` had no `~/.pi/agent`, so `pi`
started with no catalog — `pi-seed` now copies `models.json` and `settings.json` from the host's own
config at boot — and `ai-tests/battery/bin/pi-guard` read `$HOME/.local/bin/pi`, which since 2026-12-06 is
`GUARD_PI` → `pi` on `PATH` → that default. `pi-run` now exports a `PATH` that reaches both `pi`
and `node`, so that half is closed — and it is proven: the first real `pi-run` ran `t07` with
`--guard 1` on harness `a6b8135`, a pin that already carries the `c7caf0d` guard fix. The
procedure and the lines that decide it are in `../PLAN.md` (gate B1). `iptables -S` on the
switched host already shows no leftover `PI-RUNNER-OUT` chain or jump rule, so no manual rule
cleanup is needed before the probe.

The three bugs that ended the `iptables` fence, all closed, so nothing of it is left to repair:

1. **An open window while installing.** The jump to the chain went in before the chain held its
   reject, so a failure between the two left the uid open. Reversed in review: the reject exists
   first, the jump second. Never reached a host.
2. **A failed install reported as `active`.** The `ERR` trap's own last command succeeded, so
   without `exit $rc` systemd read success while the chain sat closed. Fixed in the same review.
3. **A verifier that lied, and took the deploy with it (2026-12-06).** It required the last rule to
   end at `-j REJECT`, and `iptables -S` always appends `--reject-with icmp-port-unreachable`, so a
   correctly installed fence read as missing: the armed trap closed the chain and
   `switch-to-configuration` stopped at status 4 with the host half switched. A negative test inside
   a fail-closed path turns a test bug into an outage — which is the property of the unit that
   replaced it: there is no test left to be wrong.

**Decisions still open around `pi-run` (2026-12-06).** Short on purpose; each names what decides it.
The fence question itself is closed — the `iptables` apparatus is gone in favour of the unit
property — and it reopens only as "which other mechanism", never as "the chain again", if gate B1
finds that this container does not let systemd attach the filter.

1. **Where `pi-run` and `piapi` live:** in `ai-tests`, pinned and copied by `nixos-ci` because a run
   quotes the revision it executed (recommended), or vendored under
   `hosts/nixos-pi-agent/packages/` with a second copy of the harness and its own hash.
2. **Whether `piapi` exists at all:** gate A2's rung decides. If rung 3 (`systemd-run` + `systemctl`
   + `journalctl`) already gives state, cancel and log, `piapi` shrinks to a shim and no service is
   written for it.
3. **Whether an unguarded row passes gate A2:** a `__U` folder can never be a baseline, but A2
   measures transport. Recommended: yes for the gate and recorded as one, never quoted as a
   baseline, so a `bwrap` this LXC refuses does not block the rung.
4. **The sops shape:** one secret holding the whole `models.json` (what the module does now), or a
   template that encrypts only the key and leaves the catalog readable in Git. Whoever finishes sops
   picks; the code follows in one line.
5. **`activationScripts` or `/run/secrets`:** the secret can land before `tmpfiles` creates its
   parent. The first is one line, the second survives a wiped volume.
6. **Enumerate the role variants or keep the invariant:** 24 entries in `models.json` against a rule
   that the first entry is every variant's template. Recommended: the invariant, plus a build check
   that fails when `models[0].contextWindow` widens past 65536 — the one option that stops being
   silent.

**What stands between `pi-run` and the remaining gates (2026-12-06), in order.** Gate A
(`pi --version` over SSH), the pi-seed flock fix, the harness pin (`a6b8135`, both hashes real),
`pi-cage`, `coreapi` and the first real run are all done and verified on `system-19-link`.
Remaining:

1. **Gate B1** — the slice BPF probe plus the four wrapper probes in `../PLAN.md`: does this
   container let systemd attach the cgroup filter at all, and do the `sudo -u pi-runner`
   assumptions hold.
2. **Gate A2 rungs 1–3, then Gates B2/B3**, and the `piapi` decision that rung 3 settles.
3. **The n8n side** — credential and workflows (user-owned), the two runner defects above, and
   the benchapi 8098 reachability decision for `-benchapi-url`.

The factory's shape is decided (`../PLAN.md`, session 10, 2026-12-06): a phase is a new `pi`
session with `handoff/<phase>.md`, agents stop at the pull request, `pi-land` holds the scoped push
token outside the cage, and the human merges behind `pi:approved` while any agent may raise
`pi:needs-human`. Open for this repo: `pi-land`'s token file and `/var/lib/pi-agent/work/`, and
the Forgejo side of the loop — which package the container runs (`n8n-nodes-forgejo` 0.2.0 has
**no** trigger node, so the receiver is n8n's `Webhook` node and the subscription must carry
`issue_label`/`pull_request_label`), plus the `needs-human`/`approved` label pair on each target
repo.

One finding of the 2026-12-06 review remains open, not blocking gate A:

- **Rotate the OmniRoute key.** `config/models.json` is public with `"apiKey": ""`, and
  `secrets/pi-agent.yaml` already holds only `pi-api-key` (`2026-12-06T11:26:46Z`). What is left
  is rotating the OmniRoute key itself, because the old one is in this repository's history and was
  printed to a terminal while the flip was being built.

**URGENT — DEPLOYED (2026-12-05 09:23 UTC), 13 BASE LOADS GREEN (09:39 UTC), INKLING OWED.**
The mount is now one directory per publisher and model, plus `_shared/` for the files more than one
entry needs, and the active model files point into it: the Inkling was the last one repointed and
now cites `ista-daslab-inkling-2-mini/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf`. All fifteen runtime paths
resolve on the host (`test -f`, 2026-12-05) and **the Inkling's download is complete** —
11,425,259,648 B, mtime 08:48:41 UTC, unchanged across the 08:57, 09:06 and 09:09 reads and
confirmed by the user — so the entry cites a finished file and its load is the owed experiment
(`hosts/llamaswap-lxc/MEMORY.md`).

The deploy landed at 09:23:15 UTC: `/run/current-system` is now `fih28wfqc2qadykb328rn5lbvbpkay1`
(`s6n2g2n743…` before), `llama-swap` runs
`vy1mdx9lb88iczwa4r67lqaa8lpm0ycj-llama-swap-validated-config.yaml`, its fifteen paths are the new
directories with no flat one left, and `/v1/models` lists 69 client ids. `llama-swap` fails at
load, not at start, so the other half was the loads themselves. **One request per entry on the
thirteen base ids that are not the Inkling: 13/13 `http 200`, 7-29 s each, no error body**, run
09:36:08-09:39:32 UTC detached (`setsid nohup`) after `/unload`; console and log:
`~/smoke-loads-20261205T093608Z.log` on the host, `~/smoke-loads-20261205T093608Z.log` on the dev
host, script `~/smoke-loads.sh`. The first attempt at 09:24 UTC died with its transfer because a
trailing `&` backgrounded the whole `cat && chmod && launch` chain: the script and its log stayed at
0 bytes, no model loaded and nothing ran. **The Inkling load was the owed experiment and passed on
2026-12-05:** the entry loads the re-downloaded GGUF and answers `/v1/chat/completions` in 12.24 s.
Its non-cached `/completion` hangs, which is item 13's open decision, not this mount task's.
The mount is still being worked on, so **re-read `ls -R /models` before touching a path again**:
at the 2026-12-05 09:09 UTC read two writes were in
flight, neither cited by a model file — `mradermacher-muse-glimmer-uncensored/` adding a fourth
piece (`.gguf.3`, 11.14 GB at 09:04, so those three pieces were a stalled download, not a dead
one) and a new `byteshape-qwen3.8-27b/` receiving `Qwen3.8-27B-IQ3_S-3.23bpw.gguf`, 4.07 GB and
growing. The top level still holds 7 loose GGUFs (55.6 GB) that no model file cites.

- Every path lives in the `let` at the top of each model file — `model`, `draft` where a
  speculative GGUF is served, and `lora` — and the `cmd` only interpolates them:
  `git grep -n '/models/' -- hosts/llamaswap-lxc/models`. A path change touches no client id, no
  `filters` and no preset.
- Comments keep their old paths: a header or bench comment records a measurement, not a runtime
  dependency, and repointing it would rewrite the record.
- **`/models` is the user's**: this task edits `cmd` paths in Git and nothing else, and it waits for
  the user's layout instead of inventing one. Who may write the mount: `hosts/llamaswap-lxc/AGENTS.md`.
- **Active files only.** `models/archived/*.nix` cite paths that no longer resolve and that is not
  a bug: an archived model is not served. It repoints its own path the day it is revived.
- The acceptance check is presence on the host, one line per path, not a reading of the diff. It
  reads comments too, and its two misses are both historical (`Mellum2-12B-A2.5B-Instruct-MXFP4_MOE`
  in a bench comment, the flat `Qwen3.8-27B-pi-lora-F16` in the LoRA headers); neither is a runtime
  path:
  `for p in $(grep -rhoE '/models/[A-Za-z0-9._/-]+\.(gguf|jinja)' hosts/llamaswap-lxc/models/*.nix | sort -u); do ssh nixos-llamaswap-rocm@192.168.18.11 "test -f $p" || echo "MISSING $p"; done`
- This dev host reaches the host only through Windows OpenSSH: `ssh` from Git Bash answers
  `Permission denied (publickey)` because the private key carries a passphrase and `BatchMode` cannot
  prompt for it, while `/c/Windows/System32/OpenSSH/ssh.exe` works — the Windows agent already holds
  the key.
- Then a deploy, and one load per affected entry, the Inkling last and under its own rule
  (`hosts/llamaswap-lxc/MEMORY.md`). A deploy restarts
  `llama-swap`: never push while a measurement runs.

0. **Roles for the parity run — deployed, verified 2026-11-29.** The six roles from
   `modelLib.profiles.roles` are declared on `Unsloth-gemma-4-12B-…` (replacing its
   instruct-only filter), `Unsloth-gemma-4-E4B-…`, `DavidAU-Qwen3.8-27B-…` and
   `Ukisai-Swift-1.5-Qwen3.8-27B-…` (the last keeps its bare id on `profiles.thinking` with
   presence 0). Their bare ids keep the sampling their `cmd` carries. Sampler research for the
   family, 2026-11-23: Qwen3.8 card `1.0/0.95/20` thinking and `0.7/0.80/20` instruct; DavidAU
   tester settings `temp .5-1, top_k 64, min_p .05, top_p .95` and tools at `.6-.7`; Gemma 4 card
   `1.0/0.95/64` (four independent sources). The roles still use the library's geometry until
   session 8b tunes them per model. **No deploy is owed:** `/v1/models` on the serving host
   lists six aliases on each of the four entries. Discovery and coverage are partial: Ukisai's
   five role+cross suites ran 2026-11-26/27; E4B role ids resolve but the model remains parked on
   `<unused49>`; DavidAU has only a passing supervisor `t07` probe, with its role suites waiting on
   the profile work; the last recorded Gemma 12B `MTP:<role>` probe returned `not found`, and no
   successful rediscovery is recorded by 2026-11-29. Re-discover the 12B variants in OmniRoute,
   refresh `pi`'s catalog and probe a variant before retrying its suites.
   See `../ai-tests/TASKS.md` and its model measurements for remaining evaluation work.
2. Point the n8n runner at the task broker. `N8N_RUNNERS_TASK_BROKER_URI` in
   `hosts/nixos-n8n-runner/configuration.nix` uses `5678`, which is n8n's own
   HTTP port; the task broker listens on `5679`, and `hosts/nixos-n8n` publishes
   both.
5. **The 35B is served and its roles are baselined.** `--ctx-size 163840` (ceiling 196608, re-measured
   with the spec inside: 13681 MiB, 655 MiB of margin), `-t 1`, `-b 2048 -ub 512`, **ngram-mod
   24:32:48 universal**, the six roles with budgets and the forced message, and a bare id pinned to
   the vendor `thinking` preset since 2026-11-22 (`6e4f369`). No MTP: the GGUF carries none.
   CORE `k=3`: **54/96** — `supervisor` 23/30, `integrator` 4/6, `cross` 9/12, `planner`
   4/12, `implementer` 11/30, `reviewer` 3/6 (`ai-tests/measurements/qwen3.6-35b-a3b-reap-48-v2.md`).
   **Closed 2026-11-22: `cross` reads 12/12 → 9/12 → 11/12 → 11/12 and the last two are the
   same 12 rows under the same no-filter config, so the wobble was repetition noise on `t07`,
   not the sampler.** The pinned `thinking` id ties at 11/12. That 54/96 was taken on the
   **no-filter** bare id, so the six role rows stand and the bare id owes a fresh CORE. Role+cross
   parity ran 2026-11-23 (`../ai-tests/measurements/qwen3.6-35b-a3b-reap-48-v2.md`). The
   implementer cell remains provisional: the same served `1.05` config read 18/30 then 14/30.
   Repeat the `1.0`/`1.05` A/B before quoting it (`../ai-tests/TASKS.md`); the bare-id CORE also
   remains owed after the `thinking` pin.
6. **`reasoning_effort` is a lever, and it travels from the client (decided 2026-11-20).** It
   exists only where the GGUF template implements it: the 27B base quants and the served 27B
   entry (`Ukisai Swift 1.5`) declare `{xhigh, medium, low}` and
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
   FFN-only tensors, `general.architecture = qwen35` — the architecture reported by the two active
   27B GGUFs. Plan: add `--lora /models/Qwen3.8-27B-pi-lora-F16.gguf` to the `cmd` of
   `DavidAU-Qwen3.8-27B-TBrill-50X-…` and `Ukisai-Swift-1.5-Qwen3.8-27B-…`; keep their A/B task
   ongoing. Defer the Prism ternary target until its GGUF is restored to `/models`, then consider it
   only after the first two show a win. Measure it as a candidate, same GGUF at scale 0 against 1.0,
   CORE or the role suites against its own baseline, never mixed with another knob.
   The two-arm A/B can avoid a redeploy with `--lora-init-without-apply` plus
   `POST /upstream/<model>/lora-adapters` once that POST is proven through llama-swap. Procedure:
   `skills/model-files/references/lora-adapters.md`. **Applied at scale 1.0 in both entries and
   verified deployed 2026-11-29**: the validated config llama-swap runs
   (`--config=/nix/store/…-llama-swap-validated-config.yaml`) carries
   `--lora /models/Qwen3.8-27B-pi-lora-F16.gguf` in both `cmd`s. Ukisai's five scale-1.0
   role+cross suites ran 2026-11-26/27, but timeouts and gateway errors limit the reading
   (`../ai-tests/measurements/ukisai-swift-1.5-27b.md`); DavidAU has only a passing supervisor
   `t07` probe, not a full role suite. Neither is a scale-0/1 A/B. Remaining: prove the POST, then
   measure scale 0 against scale 1 on the same tests (the bare id has no role suite, so start with
   `--triage` on the DavidAU entry and only spend a CORE if it does not lose).
8. **Two packaging cleanups the Vulkan review found (2026-11-27) — now optional (`docs/adr/0006`).**
   In
   `hosts/llamaswap-lxc/packages/llama-cpp/default.nix`: `-DGGML_CUDA_FA_ALL_QUANTS=ON` is a
   CUDA/HIP-only option and is passed on the Vulkan host too — make it
   `lib.optionals isLlamacppRocm`. And add an assert that the Vulkan build actually carries
   `-DGGML_VULKAN=ON` in `oldAttrs.cmakeFlags`, the way the build-number pair is asserted, so a
   wrong `vulkanSupport` ternary fails at evaluation instead of shipping a CPU-only binary. If
   chosen, both need a rebuild and a deploy of `nixos-llamaswap-vulkan` (dispatch,
   `target: vulkan`); with the profile demoted to a bench, they are not prerequisites for serving.
10. **A deploy rebuilds llama.cpp from scratch when the GC has taken the closure (2026-11-29).**
    `nix-gc.service` on `.10` deleted **1564 paths / 9.8 GiB** at 18:52 with
    `--delete-older-than 3d` (`common/config/default.nix`), including ROCm 7.2.4 and the
    `llama-cpp-v1.1.0` build: `.10` builds the llamaswap system but is not its consumer, so
    nothing roots it there. The manual deploy then took 40+ min against the usual ~15
    (1.9 GiB re-fetched, `llama-cpp` compiled from source). Two fixes, both to review:
    build on the host that owns the result (`--build-host nixos-llamaswap-rocm@192.168.18.11`,
    where the derivation already exists and is rooted), or add a GC root for each deployed
    toplevel on `.10`.
11. **The mirror sync delays every workflow change by up to an hour (2026-11-29).** A push to
    GitHub is not visible to the runner until Forgejo's pull mirror syncs, so a fix to
    `.forgejo/workflows/` can be dispatched against the old file — exactly what happened with
    the measurement guard. Documented in `INFRA.md`; force it from the mirror's settings when a
    workflow change has to be tested now.
12. **User-owned: download both Mellum Instruct GGUFs to `/models`.** Download
    [`JetBrains/Mellum2-12B-A2.5B-Instruct-GGUF-Q4_K_M`](https://huggingface.co/JetBrains/Mellum2-12B-A2.5B-Instruct-GGUF-Q4_K_M)
    as `Mellum2-12B-A2.5B-Instruct-Q4_K_M.gguf` and
    [`JetBrains/Mellum2.1-12B-A2.5B-Instruct-GGUF`](https://huggingface.co/JetBrains/Mellum2.1-12B-A2.5B-Instruct-GGUF)
    as `Mellum2.1-12B-A2.5B-Instruct-Q4_K_M.gguf`. Add model entries only after both downloads
    are present.
13. **The three pre-spec entries are deployed and their spec/context work is measured.** The
     Inkling GSQ, the 27B and the 9B are listed in `/v1/models`; the Inkling and the 27B serve
     `--ctx-size 32768` with no `--spec-*`, the 9B serves `65536` with a bare
     `--spec-type ngram-mod`. Both `-t 8` grids are complete
     (`../llama-bench-runner/measurements/`): the 27B's best pair is `-b 256 -ub 128` (pp512
     64.94, pp4096 62.27, tg128 7.76), and the 9B's best tg is `256/512` (23.90 against 23.48)
     but fails the base-preset gate, so `-b 256 -ub 128` stands for both. **The Inkling does not
     take its grid winner:** at ctx 32768, `-b 2048 -ub 512` never finished a 2401-token prompt
     (1189 s, 38 min CPU, killed), while `-b 256 -ub 128` served it at pp 65.82 / tg 11.84 t/s,
     so the entry carries 256/128. Its base record still has one incomplete ROCm allocation cell
     (`-b 4096 -ub 4096`, `pp4096`), a benchmark caveat, not a health failure.
     **Spec results (2026-12-03, build `1715275`):** both Bonsai GGUFs take `ngram-mod`. The 9B
     keeps `24:16:48` at 1.082x (+6.3 % over the default triple; its whole 45-arm family sits
     between 0.979x and 1.082x). The 27B takes **`48:8:64` at 4.235x** over the full 45-arm
     grid and three refine rounds — the four-arm shortcut's `24:16:48` was 3.108x, so the
     shortcut's corner cost 36 %. MTP is embedded and unused: 10.77 t/s alone, and the pair
     reads 1.831x at the shortcut's triple and 1.907x at `48:8:64`, 55 % under ngram solo.
     Both windows stop at the 64k policy ceiling and fit: 9B VmHWM 4992 MiB at 65536 (9344 MiB
     of margin), 27B VmHWM 11968 MiB at 65536 (2368 MiB, read 30 MiB optimistic now that the
     entry carries `48:8:64`). The Inkling has **no** speculative path deployed, and its
     ngram family is unswept: one arm ran at llama.cpp's default triple and read 0.771x
     (46.27 against 60.05 t/s), its `dspark-…` draft is a `dflash` file the loader rejects,
     and the ngram arm peaked at 14302 MiB before the next load faulted. The default triple
     is the one the 27B showed to be 36 % off its grid's winner, so one arm does not close
     the family. **Its KV decision is taken (2026-12-04):** at 32768 the quantised cache is
     faster and smaller — `q8_0/q8_0` 7.79 t/s against 5.87 `f16/f16` (+33 %), 571 MiB less;
     `q8_0/q4_0` 8.02 (+37 %), 727 MiB less — at a d0 cost of 1.5–1.8 %. **The entry serves
     `-ctk q8_0 -ctv q8_0` since `1923625` (2026-12-04), deployed.** That KV pair has a live
     fault: with `--cache-ram 512 --ctx-checkpoints 4`, a `/completion` with
     `"cache_prompt": false` and a prompt long enough to fill a checkpoint never answers (4,260
     chars: no reply at 150 s or 90 s; one token answers in 0.5 s), and the server stays `ready`
     until `/unload`. `/v1/chat/completions` is unaffected, which is why `pi` works. Verified on
     the served entry on 2026-12-05 (`../llama-bench-runner/measurements/validation-2026-12-05.md`).
     **Open decision:** revert the entry to `f16/f16`, or drop `--cache-ram`/`--ctx-checkpoints`
     — the sweep showed `--cache-ram 0` makes the same call return. q4_0 on V still owes CORE
     for its quality.
     Open here: CORE `-k 3` on each of the three once the user registers them (registration is
     user-owned and waits on spec and ctx; the 27B and the Inkling serve no role ids), the 27B's
     `CACHE=1` full-fill pass before its
     window goes to 65536, and the Inkling's reduced ngram sweep (six to eight triples around
     `48:8:64`) under the quantised cache, then its ceiling. Both Bonsai presets are
     deployed; the Inkling keeps no spec.
     None is parity-ready. The 9B and 27B specs are closed; no further refine is owed on them.
     Records:
     `../llama-bench-runner/measurements/{ternary-bonsai-2-9b-q2_0,ternary-bonsai-2.5-27b-q2_0-mtp,inkling-2-mini-gsq-rco-iq3_s}/`.
     The exact official Mainline_Support `Inkling-2-Mini-UD-IQ3_XXS.gguf` remains blocked
     until the user downloads it. It is a separate GGUF: do not add, serve or measure it
     before it is present. The existing IQ2_XXS health check (`pp16=41.22`, `tg64=14.32`)
     passed but is not a substitute.

**The bench API: deployed on `nixos-llamaswap-rocm` (2026-12-05).** The service belongs to
`../llama-bench-runner` (`cmd/benchapi`; its `TASKS.md` carries the task order and its
`DECISIONS.md` the 2026-12-05 decisions). This repo holds the deployment side:
`hosts/llamaswap-lxc/packages/benchapi` builds it with `buildGoModule` from the `llamaBenchRunner`
pin it already fetches (`subPackages = ["cmd/benchapi"]`, `vendorHash = null`: the module has no
dependency); `hosts/llamaswap-lxc/configuration.nix` adds the unit (user `${hostName}`,
`LoadCredential` from `/var/lib/benchapi/token`, `Restart = on-failure`, and a `path` with the
tools the instruments call, because a unit's PATH is not the login shell's), `tmpfiles` for
`/var/lib/benchapi` and its `runs/`, and the firewall rule `iptables -A nixos-fw -p tcp -s
192.168.18.22 --dport 8098 -j nixos-fw-accept`. That rule is `networking.firewall.extraCommands`
on purpose: the iptables backend is the default here (`networking.nftables.enable` is false), and
its sibling `extraInputRules` is declared by the nftables backend and **silently ignored** by this
one — a rule that evaluates and does not exist. Service and port are both gated on
`isLlamacppRocm`: only the ROCm host serves, the Vulkan one is bench-only.

Landed on 2026-12-05: `/var/lib/benchapi/token` (0400, written by hand), the `nix build` and the
switch, `systemctl is-active benchapi`, `ss -ltnp` on 8098, and a connection from `192.168.18.100`
timed out as it must. The pin first reached `9f52d02`, the first one whose `go test` passes: `*.log`
was hiding the five verdict fixtures, so the package could not build from `0e7962e`. Two bugs
surfaced only against the live service and are fixed in the pin `540f23a`: `runningBusy` read
llama-swap's `{"running":[]}` as a busy host, so every `POST /runs` was a 409, and `run_lock`'s
`exec 9<&3 2>/dev/null` made that redirect permanent, so a failing instrument logged nothing. Open:
the n8n credential and the five workflows, in `../llama-bench-runner` (`TASKS.md` 9-10). The flock
conflict that blocked the first real run is fixed there (`0e7962e`): the API hands its locked file
over as fd 3 with `BENCH_LOCK_FD=3`, and `run-lock.sh` duplicates it instead of opening the file
again.
