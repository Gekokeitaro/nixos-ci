# MEMORY.md — nixos-ci

> Live state of the hosts: what is deployed, where it runs, and where the
> evidence sits. **Read it at the start of a session and update it at the end.**
> Rules in `AGENTS.md`, decisions in `DECISIONS.md`, addresses and ports in
> `INFRA.md`, open work in `TASKS.md`, workspace state in the root `MEMORY.md`.

Last updated: 2026-12-13.

## Current deployment (2026-12-13)

- `nixos-llamaswap-rocm`: `sbplr14wqvdcpz9zc0gsfwc12cskixpf`; llama.cpp **v1.1.0**
  (`b12774-1715275`), 14 models, `tg64` 11.65 after the switch; bench scripts pin `6e5b3fc`
  (the deploy bumps it; the committed pin is `d44a2b9b`).
- `nixos-pi-agent`: `bx6vvgz8srhkdk3wwgm3fcfab325m82k`; harness `REVISION` `dacd7ac`,
  `coreapi` on 8097, `pi-seed` and `pi-fence` active; CORE smoke `t07` 1/1 OK in 77 s, 0 ERR.
- `nixos-n8n`: n8n 2.38.7; the factory door and the bench forms are imported. `coreapi.json` and
  `benchapi.json` are generated (`nix build .#n8n-workflows`); `core-run`, `core-reconcile` and
  `core-curator` are instance exports kept as templates. The import stays manual.
- `nixos-llamaswap-vulkan`: wedged since 2026-11-29; never a serving fallback (ADR 0006).

## Working tree

`main` matches `origin/main` and the running system renders every Bonsai preset in `main`. The
first deploy came on **2026-12-03 09:35 UTC** (`gqqlppz…`), when the mirror sync arrived as a
push event and llama-swap restarted with `ngram-mod` in both Bonsai entries. The second arrived
the same way on **2026-12-04 08:45:43 UTC** (`ActiveEnterTimestamp`): the config running then was
`/nix/store/7pqgxy4ni799aa2hb90aimypq87bjxhm-llama-swap-validated-config.yaml` under
`/nix/store/p6zr417csiln6qaryw3dxkp3ny13d2dr-nixos-system-nixos-llamaswap-rocm-26.11.20261119.0bb8272`,
and it rendered the 27B with `--spec-ngram-mod-n-match 48 --n-min 8 --n-max 64` (4.235x) and
the 9B with `24:16:48`, the Inkling with no spec flags. Both presets are live; nothing about
them is pending publication. The renamed workflow is reachable
from n8n, and the user confirmed an n8n-triggered ROCm deploy succeeded on **2026-11-30**
(workflow contract: `docs/adr/0005`). `nixos-ci` itself was later applied by hand on
**2026-12-06 13:34** (`system-32-link`), removing the failed `docker` runner, and
`nixos-llamaswap-rocm` switched to `k69ccly7…` on **2026-12-07 17:43 UTC** (nixpkgs
`27.05.20261201.c555305`, the 2026-12-07 bench fixes); `nixos-pi-agent` followed at 18:33
the same day. **The run lock is applied and validated:**
the `tmpfiles` rule and the `llama-bench-runner` copies that take it reached the host on
2026-12-05. `/run/current-system` is now `n1nwhznfmvfc5lvb9lpwxl6wr3qwfgf5-…` (the 09:23
generation was `fih28wf…`, the 11:07 one that added `tmpfiles` was `6maxxhqb0…`); the 15:15:16
switch carried the runner's `392d37f`, whose `run-lock.sh` splits a missing lock file from an
unreadable one and whose `bench_model.sh` also refuses behind a live `llama-server`.
`/run/llama-bench/run.lock` is `0644` and the six instruments refuse while it is held. The host
rebooted at 15:36 and `tmpfiles` recreated the file in the emptied `/run` (mtime 15:36:12), the
last check task 7 owed (`../llama-bench-runner/measurements/validation-2026-12-05.md`, P2b).

Both llama-swap hosts were switched on **2026-11-27**: ROCm at 10:32 UTC by the
workflow, Vulkan at 10:47 by hand. **`v1.1.0` (`b12774-1715275`) is the pin again**,
after ADR 0011 sent it back from v1.1.1: that build reset the ROCm GPU (`MODE2`)
three times inside 30–45 minutes of spec load on 2026-12-07, while v1.1.0 completed
the same 45-arm grid with no event. The Vulkan host
has been wedged since 2026-11-29 and its build is unread. The 2026-11-24 note (`4803b6d`, generation
145, `v1.0.0`) no longer describes either host. Both hosts deploy from one workflow,
`deploy-llamaswap.yml`: ROCm on a push, Vulkan only with `target: vulkan` or
`both` (`docs/adr/0005`).
A push to `main` deploys: **the job log records whether the switch ran**, and it, not this file,
holds the revision. An hourly mirror sync also arrives as a push event, so a restart of
`llama-swap` alone is not proof of a deploy — the **generation** is
(`readlink -f /run/current-system`). Earlier switches read here: `f84b0fc` at 18:10, `8644dc7` at
07:59, `f2ed2c4` on 2026-11-23 21:16.

## /models (2026-12-05, after the reorganisation)

The bind mount is one ZFS dataset, `rpool/data/llm-models`, **195 GiB used, 566 GiB free**, and it is
not in Git, so the repository never sees it. Every move, download and deletion happens on the
Proxmox side, by the user (`hosts/llamaswap-lxc/AGENTS.md` owns why). **The reorganisation landed**
on 2026-12-04 between 20:37 and 21:39: the mount is now one directory per publisher and model
(`unsloth-gemma-4-12b/`, `jetbrains-mellum2.1-12b/`, `prism-ml-ternary-bonsai-9b/`, …) plus
`_shared/` for what more than one entry needs, which holds `adapters/Qwen3.8-27B-pi-lora-F16.gguf`
(the LoRA the two 27B entries load), the two `Qwen3.5-9B` drafts and `Qwen-Fixed-Chat-Templates`.
The model files were repointed on 2026-12-05 and all fifteen runtime paths resolve, and the deploy
landed that day at 09:23 UTC under generation `fih28wf…`; a later switch that day moved
`/run/current-system` to `6maxxhqb0…` with the run lock, and the 15:15 one to `n1nwhznfmvfc…` with
the runner's `392d37f` — llama-swap kept the same validated config throughout: it cites the fifteen
new directories with no flat path left, and `/v1/models` lists 64 client ids. **The thirteen base loads passed** on 2026-12-05 09:36-09:39 UTC: one chat request per base id that
is not the Inkling, 13/13 `http 200` in 7-29 s, no error body (`~/smoke-loads-20261205T093608Z.log`, host
and dev host). The Inkling loads too and answered chat in 12.24 s on 2026-12-05, so it is serving:
what stays open is its `/completion` fault (`TASKS.md` item 13), not a load. The Inkling's IQ3_S is **complete**:
11,425,259,648 B at mtime 08:48:41 UTC, unchanged across the 08:57, 09:06 and 09:09 reads, and the
user confirms it (`hosts/llamaswap-lxc/MEMORY.md`). Two writes are in flight at that last read and
neither is a runtime path: `mradermacher-muse-glimmer-uncensored/` took a fourth piece (`.gguf.3`,
11.14 GB at 09:04, so the three pieces of that evening were a stalled download, not a dead one) and
a new `byteshape-qwen3.8-27b/` is receiving `Qwen3.8-27B-IQ3_S-3.23bpw.gguf`, 4.07 GB and growing.
What sits at the top level — `LFM3-*`, `Muse-Glimmer-30B-IQ2_M`, `OpenAI-20B-NEO-MXFP4_MOE4`, the
two `Qwen3.8-27B-IQ*` and `raon-1-nano` — is referenced by no active model file: that is
deliberate inventory for later trials, not garbage, and it is not tracked as a task.

## Hosts

| Host | Service | Deployed | Status |
|---|---|---|---|
| `nixos-ci` | builds LXC images and runs the Forgejo host runner | `system-32-link` (`2whbp1zkl05i4n2in7nq5rdc4gkd7kzq`, applied 2026-12-06 13:34) | `forgejo-runner-ci` (`host:host`) is `active`; the old `forgejo-runner-nixos-runner` (`docker`) is `inactive` / removed |
| `nixos-llamaswap-rocm` | llama-swap + llama.cpp (ROCm) + **benchapi** (unit, port 8098, `.22` only) | `5fv2kjgb…` (`nixos-system-nixos-llamaswap-rocm-27.05.20261201.c555305`, switched 2026-12-10 14:13 UTC); serves `llama-cpp-v1.1.0`, build `b12774-1715275`; the 2026-12-09/10 switches added `GET /models` and the widened benchapi stages | `llama-swap` and `benchapi` `active`; the 2026-12-07 bench fixes are proven live; **v1.1.1 resets the GPU** (`MODE2`, three times in 30–45 min, always leaving `tg64 4.31`) and is condemned (ADR 0011), while v1.1.0 completed the 45-arm grid with guards 24.99–25.44 and no reset |
| `nixos-llamaswap-vulkan` | llama-swap + llama.cpp (Vulkan), bench only | switch 2026-11-27 10:47 UTC by hand; build `b12774-1715275` then, unread since it wedged | **not a serving fallback** (`docs/adr/0006`): loses the device under every configuration tried, and the wedge takes the ROCm host with it; **wedged since 2026-11-29 20:04 UTC until the Proxmox host is power-cycled** (`No route to host` on 2026-12-06) |
| `nixos-pi-agent` | `pi` sessions against OmniRoute + `coreapi` run host | `161cc3z8…` (`nixos-system-nixos-27.05.20261201.c555305`, switched 2026-12-10 18:33 UTC by dispatch) | reachable by SSH (`sudo -n` works); `pi` `1.7.0`, `pi-run` and `pi-cage` (`pi-cage pi --version` as `pi-runner` → `1.7.0`) present; `pi-seed` `active` (the `util-linux`/`flock` fix holds), `pi-catalog`, `pi-agent-sync`, `coreapi` `active` on 8097 (`/var/lib/coreapi/token` 0400, by hand); `loop-police.ts` in `/var/lib/pi-agent/.pi/agent/extensions/`; seeded harness `REVISION` `e826317…` (the third dispatch of 2026-12-10; `facf73b…` came at 08:28, `5566d27…` at 12:45) — the committed `aiTestsRev` is `c0a4c4d`, and the dispatch bumps it uncommitted, so the job log is its record (fetchgit SRI and `pnpmDeps` both real); `pi-runner.slice` carries no IP property (its cgroup filter was inert — no BPF in this LXC), and the fence is `pi-fence` `active` with three chains keyed on uid (`PI-RUNNER-OUT` + `-OUT6` for `pi-runner`, `PI-FENCE-coreapi` and `PI-FENCE-pi-land`); first real `pi-run` (`t07`, k=1, `__G`) and a real `POST /runs` to coreapi (`done`, 76 s, parsed `result`) prove the n8n path end to end except n8n itself; **Gate B1 is met and deployed (2026-12-09 18:05 UTC).** The slice's `IPAddressDeny` was measured inert — this unprivileged LXC can load no BPF program at all (`bpftool feature probe`: every type NOT available), so no Proxmox setting fixes it short of `unprivileged: 0`. The fence is netfilter keyed on the uid: `pi-fence.service` owns `PI-RUNNER-OUT` (loopback, `192.168.18.28:20128/tcp`, one REJECT installed before the jump) and `PI-RUNNER-OUT6` for the `fe80::/64` neighbours; `pi-fence-check` proves it with sockets as the run user (gateway up on 20128 and down on 22, LAN and internet down, loopback up both families); every chain starts with `-m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`, because `-m owner` matches the socket's uid and without it a fenced service answers nobody — that is what made n8n time out on `.24:8097` on 2026-12-09 while loopback returned 200; `pi-run` refuses to start while the check fails. **n8n works end to end (2026-12-09 20:12 UTC)**: once the credential carried `Bearer `, the webhook was accepted and run `20261209T201258Z-f6e294` ended `done` in 81 s with `0 ERR_API`, `0 ERR_EVAL` and a verdict — the `FAIL` row was the test body's `timeout: 5`, not the transport. Two more uids that parse untrusted input are fenced the same way: `coreapi` to llama-swap only (`Requires=pi-fence`, so a failed fence keeps the API down instead of serving a blind gate) and `pi-land` to Forgejo only. Measured live: `.28:20128` up, `.28:22`/`.11:8080`/`1.1.1.1:53` down, loopback up; `coreapi` `/readyz` 200. The route there cost three dispatches — two built a stale generation because the Forgejo mirror lagged, one failed at status 127 (`setpriv --reset-env` + a bare binary name) and one on a single gateway connect inside a 3 s window, now retried 3×; A2 rungs 2–3 measured on 2026-12-10: rung 2 ran `prep -refresh` plus `pi-run task --phase plan --role planner` on that harness, `exit 0` in 96 s with `handoff/plan.md` and `run.json` `stage=task state=done` (run `20261210T084411Z`, unit `pi-task-20261210T084408-47855`); its first attempt aborted at 30 s on a stalled 9B slot (2132 prompt tokens, 0 processed, `/running` reading `ready`) and `GET /unload` cleared it. Rung 3 proved `systemd-run` state with `MainPID`, a refused duplicate unit name, `journalctl` lines, `systemctl stop` and `--collect` leaving `LoadState=not-found`. B3 is the 2026-12-08 CORE (96 rows through `pi-run`, 15 `OK`, `exit 0`) and B2's reachability follows from it — both recorded as gates in `TASKS.md`. **The 12:45 dispatch carried `ai-tests 5566d27` (the `coreapi` CAS)**: `POST /runs` (core, `t07`, k=1) was polled 367 times from `.22` while it ran and ended `done`, `1 OK`, no reverted `running` — the lost update is dead on the deployed binary. That run's `unit` read `pi-run-…service;.service`: the parser ran past the invocation id. `ai-tests e826317` stops it at the semicolon (test first), the 12:53 dispatch deployed it, and a fresh `POST /runs` then returned `pi-run-20261210T125334-54884.service` exactly; its row was `FAIL` — a model result, `0 ERR_API`. **Acceptance done 2026-12-09**: manual `pi-run … -t t07 -k 1` → `t07 OK 5/5`, 126 s, `exit 0`, and `meta.json` carries `unit`, `cgroup`, `harness_rev 0677d4e…` and `extensions` (loop-police 1.14.1 + its JSON), with `run.json` in the `{plan,run}` shape; `POST /runs` (core, t07) → 202 → `done`, `verdict: 1 OK … of 1 rows`; the `timeout` knob is honoured (5 s → `1 TIMEOUT`); a second concurrent `POST /runs` answers **409** `a run is already in progress … this host measures one battery at a time` (the older note expected 202/202, which predates the occupancy fix), and a repeat on a folder that already holds `batches.tsv` answers 409 naming `archive:true`. During the live run the fence held: `.11:8080` and `1.1.1.1:53` blocked, `.28:20128` connected. `pi-land` is live for the factory: `/var/lib/pi-land/token` (0400 `pi-land:pi-land`, 40 chars) authenticates against Forgejo and sees exactly `WitchyRepo/pi-factory-sandbox`; `prep`'s two blockers are cleared on the host: `git` answers under `sudo -u pi-land` (2.56.1) and the token reaches `http://`. A real factory phase ran on the sandbox on 2026-12-09 (generation `w9qn0ibm…`): `prep` → clone on `task/sandbox`, then `pi-run task --phase plan --role planner` exited 0 in 92 s with `handoff/plan.md` and `run.json` `stage=task`; Forgejo stayed blocked during the phase, as it must. A `loop-police:detection` line still needs a degenerate session, and `pi-land`'s land verb (push + PR) has not been exercised. `coreapi`'s lost update is fixed in `ai-tests 9fe1c4e` (a version token makes `Save` a compare-and-swap, the runner re-reads the version when a poll moved the record, and `TestServeRunFillsUnit` is untouched); it ships in the next dispatch, not this one. **M1 closed 2026-12-10:** `pi:approved` on issue 3 reached n8n's `forgejo-events`, `Evento` (label set from `issue.labels[]`) started a `task` phase on the 35B through the `factory_roles` table (`<model>:implementer`); the pi catalogue is now generated from `/v1/models` (39 ids with role variants, `nixos-ci d892135`, seeded 18:34), the phase ended `done` in 317 s with its handoff, `pi-land` pushed `task/3` and opened PR #4 (handoff commented) and the human merged it. The 35B did not degenerate where the 9B did (23 min, `loop-short`, cancelled). **Cancel fixed and verified (2026-12-10 19:33):** a cancelled run stops its transient unit through the sudoers rule; run `20261210T193329Z-83e312` was cancelled in 12 s and its unit read `inactive`/`not-found` with no `pi-runner` process left. The `pi-land` PR body now carries the handoff instead of the host path. `benchapi` 8098 stays n8n-only by decision, `-benchapi-url` unset. OmniRoute key rotated 2026-12-09 — nothing owed. **n8n's factory key (2026-12-10):** the shared
`nixosN8nSep2026` key is passphrase-protected and unusable by a service, so n8n holds a dedicated
`n8n-factory` key without a passphrase as the credential `pi-agent .24` (id `piagent024cred01`, host
`.24`, user `nixos-pi-agent`); its public half sits in `/home/nixos-pi-agent/.ssh/authorized_keys`
because sshd reads `%h/.ssh/authorized_keys`, and it is declared in the host's `configuration.nix`
so the next dispatch makes it permanent — `ssh -i` from `.22` already answers `hostname`. **Owed
(2026-12-11):** the host runs a `pi-land`/`pi-run` from before `ai-tests 22acb5b` (PR review sync,
`comment -spec`, symlink refusals, token out of argv) and `c8a1962` (the `running` task record) and
before `nixos-ci 4ff6c38` (that record); push both, bump `aiTestsRev`, dispatch `deploy-pi-agent`,
then import the 101-node door |

`nixos-forgejo` hosts Forgejo with Actions active and registration closed. **The factory's bot
exists (2026-12-10):** user `pi-bot` (id 3, not admin), collaborator with write on
`WitchyRepo/pi-factory-sandbox`; `/var/lib/pi-land/token` on `.24` is now its token
(`write:repository`, `write:issue`, `read:user`) and the human one it replaced is kept beside it as
`token.pre-bot`. The repo carries the three labels the cycle uses (`pi:plan`, `pi:approved`,
`pi:needs-human`), `main` is protected (`enable_push=false`, admins bypass) and the webhook now also
receives `issue_comment`. Deleting a token in 15.0.12 is the self route and demands basic auth — the
admin route is newer than the deployed binary — so the cleanup borrowed a temporary admin account;
`nixos-ci` runs the `ci` (`host:host`) runner (applied at `system-32-link`, with
the unused `nixos-runner` (`docker`) runner and Podman removed). The rest
(`nixos-n8n`, `nixos-n8n-runner`, `nixos-omniroute`, `nixos-postgresql`,
`nixos-hindsight`, `nixos-calibre-wa`) records no state here, with one exception worth measuring:
**n8n and its runners are both `:stable` and match only by luck.** Read on 2026-12-09:
`docker.io/n8nio/n8n:2.38.7` on `.22` (digest `ed31254f…`) and `docker.io/n8nio/runners:2.38.7` on
`.23` (digest `8a3d06d4…`) — same version, different images, pulled independently on two hosts. n8n
refuses a runner whose version differs, and nothing pinned either tag until 2026-12-09, so a
`:stable` rebuild on one host alone would have broken the pair. **Pinned since 2026-12-09**:
`common/n8n-version.nix` holds `2.38.7` and both hosts read it, so the two cannot drift; each host
still needs its own switch for the pin to be live.

**benchapi on `nixos-llamaswap-rocm`** (deployed 2026-12-05 from pin `540f23a`, active): unit `benchapi`, user
`nixos-llamaswap-rocm` / group `users`, `ExecStart` `benchapi -addr 0.0.0.0:8098 -bin /nix/store/…-llama-bench-runner-scripts/bin`
(the rest come from the binary's defaults, which the unit test pins),
`LoadCredential` from `/var/lib/benchapi/token` (0400, written by hand), `Restart=on-failure`,
tmpfiles for `/var/lib/benchapi{,/runs}`, firewall `iptables -A nixos-fw -p tcp -s
192.168.18.22 --dport 8098 -j nixos-fw-accept`. Built from the `llamaBenchRunner` pin via
`buildGoModule` (`cmd/benchapi`, `vendorHash = null`).

## llama.cpp

The tree pins **`v1.1.0`**, after ADR 0011 sent it back from v1.1.1: that build reset the
ROCm GPU (`MODE2`) within 30–45 minutes of spec load on 2026-12-07, three times, while
v1.1.0 completed a 45-arm grid with no event. The values that change on an upgrade —
`version`, `rev`, `hash`,
`npmHash` — plus `buildNumber`, live in `hosts/llamaswap-lxc/packages/llama-cpp/versions.nix`, and
`nix run .#update-llama-cpp` is its only writer (`e39465a FIX - Derive llama.cpp build info from a
single pinned commit`). `rev` is the **commit behind the annotated tag**, and `buildCommit` and
`buildNumber` are derived from it instead of inherited: until 2026-11-27 the package kept nixpkgs'
`b11960`/`8642541` — the metadata of **0.8.0** — so `/props` reported `b11960-v1.0.0`, a pair that
belonged to no release of ours. Expected once this pin is built: **`b12774 (1715275)`**.

**One hang on v1.1.0 too (2026-12-08).** A CORE on `Ternary Bonsai 2 9B` left one
`llama-server` slot frozen in prefill for ~25 minutes (`n_prompt_tokens_processed`
256 of 512, `n_decoded 0`, GPU 100 % at 2200 MHz) while OmniRoute expired every queued
request at its 30 s `maxWaitMs`; `curl /unload` cleared it, the next request measured,
and no reset followed. `tg64` read 25.41 at the start of the day's battery and 24.28
after six hours of CORE. So the hang is not exclusive to v1.1.1 — the pin stays, but a
stalled slot is the first thing to check before blaming the gateway. Evidence:
`../llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-08.md`.

`nixos-llamaswap-rocm` serves **`b12774-1715275`** (v1.1.0, `/props` read 2026-12-07 after
the rollback), so the pair that belonged to no release of ours (`b11960-v1.0.0`) is gone
from what runs; a `/props` reading is the check after any later switch. The Vulkan host is unreachable
while wedged, so its build has not been read since 2026-11-27. `v0.9.0` (build
8642541, the previous confirmed state) no longer runs: the 2026-11-12 battery and the
`v0.9.0` spec sweep were measured on it, and their numbers are in `../llama-bench-runner/`. The store path changes
with every version: take the newest of `ls -lut /nix/store | grep llamacpp` before quoting
what serves today.

The committed benchmark-scripts pin is `llamaBenchRunner`, rev
`d44a2b9bdab6661fac65d51fa6dcb8590141a650`. The deploy workflow bumps it in its
own checkout, so the deployed scripts can be ahead of that pin and the job log is
the record of what each deploy resolved (see `AGENTS.md`).

## Verified

- The fragment-library refactor preserves behaviour at the llama-swap argument
  level. `e52c157` (last commit before it) and `1089dc0 REFACTOR - Migrate the
  model files to the fragment library` (`7ca3eed` added the library) both
  render 17 model ids, with identical `filters`. The `cmd` text differs on 16
  models only in flag order, blank lines and Nix float formatting
  (`--spec-draft-p-min 0.6` → `0.600000`), and a shell-token comparison found
  identical argv on all 17. Measured 2026-11-19 by `nix eval` of
  `config.services.llama-swap.settings.models` on a path flake of each commit,
  then a shell-token comparison of every `cmd`.

## Served configuration

`nixos-llamaswap-rocm` serves `Qwen3.5-9B-UD-Q4_K_XL` under one
`draft-mtp,ngram-mod` preset (`--spec-draft-n-max 1`, 24:32:64) at
`--ctx-size 163840`, as the bare id plus `:planner`, `:implementer`, `:reviewer`,
`:supervisor`, `:integrator` and `:instruct`; the file writes those flags itself,
the combo spanning two spec types. `e9d4069` landed the preset, `f9a1c32`
corrected its header, and it was deployed on 2026-11-18. Spark X2.6 4B serves at
`196608` with the default chain and no spec. **Inkling GSQ and both Bonsai GGUFs** joined
`/v1/models` on 2026-12-02: the 9B serves `65536` with `--spec-type ngram-mod`, the 27B
`32768` with `--spec-type ngram-mod` 48:8:64, and the Inkling `32768` with no `filters` and no spec. The
Inkling loads and answers `/v1/chat/completions` (12.24 s on 2026-12-05), but its served
`-ctk q8_0 -ctv q8_0` with `--cache-ram 512 --ctx-checkpoints 4` hangs a non-cached
`/completion` with a real prompt until `/unload`; the entry's fix is open in `TASKS.md` item 13
(`../llama-bench-runner/measurements/validation-2026-12-05.md`). The 9B serves
the measured triple `24:16:48` (1.082x) and the 27B the measured `48:8:64` (4.235x) — both
`ngram-mod`, both in `cmd`; the 27B's flags are newer than the last published commit. The
Inkling keeps no speculative path because none pays on this build
(`../llama-bench-runner/measurements/`), so neither does it gain one from this session.
`Unsloth Qwen3.6 35B A3B REAP 48 v2`
serves `--ctx-size 163840`, `-t 1 -b 2048 -ub 512`, `ngram-mod` 24:32:48 and the
six roles, with **no MTP: the GGUF carries none**; its bare id was pinned to the
vendor's `thinking` preset on 2026-11-22 (`6e4f369`), which retires the no-filter
CORE the 54/96 was measured on. **Gemma 4 12B** serves the card's preset
(`--temp 1 --top-p 0.95 --top-k 64`) on the bare id and, on the `MTP` entry, the measured
two-family combination (`ngram-mod,draft-mtp`, `--spec-draft-n-max 8 --spec-draft-p-min 0.4`,
ngram 12:32:64, 3.604× global at temp 1); both entries carry the six roles and both serve
`--ctx-size 262144`, confirmed on the served entry (`/props` `n_ctx: 262144`), where the combo
peaks at 12879 MiB at load. **Gemma 4 E4B**
serves the tuned draft (`draft-mtp`, n-max 2, p-min 0.8, `greedy`) at `--ctx-size 131072` —
its GGUF's training context, which llama.cpp capped 262144 down to — with the card's sampling
and the six roles; `ngram-mod` was dropped after reading 1.684× against the draft's
1.847×. **`David AU TBrill 50X`** serves `draft-mtp` n-max 2 (embedded heads) and
**`Ukisai Swift 1.5`** serves `ngram-mod` 12:32:64 (no draft), both at `65536` with the six roles
and `--lora /models/Qwen3.8-27B-pi-lora-F16.gguf` at scale 1.0. **Both 27Bs serve 64k by decision
(2026-11-24)**: the load peak is 15507 MiB, over the 14336 frame and under the 16 GiB soft ceiling,
and the user chose to keep 64k even if the session pass runs thin. Neither has a LoRA A/B, and
Ukisai still owes its base battery. The numbers behind the presets are in
`../llama-bench-runner/measurements/` (`qwen3.5-9b-ud-q4_k_xl/`, `spark-x2.6-4b-q8_0.md`,
`qwen3.6-35b-a3b-reap-48-v2.md`, `gemma-4-12b-it-qat-ud-q4-k-xl.md`, and the 27B file). Host
tuning and open items: `hosts/llamaswap-lxc/MEMORY.md`.
