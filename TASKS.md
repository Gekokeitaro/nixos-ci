# TASKS.md — nixos-ci

Open work of this repository. A task is deleted when it lands; what it taught
moves to the file that owns it.

## Pending

### #76 — verify the private database pilot

After static source verification, follow the [guest switch order](hosts/nixos-postgresql/README.md#private-database-pilot).
Record routes, Podman subnet, new PostgreSQL sessions, negative access check,
Hindsight and backup results, and the [runbook](../docs/runbooks/76-private-network.md)
observation window in #76. Keep both n8n paths until rollback is released.

### Static LXC cutover — verify on hosts (2026-12-15)

1. Drain runs and pause factory jobs and automatic deployments **before** mirror sync:
   this flake change can switch ROCm on push. Check for queued legacy gateway jobs.
   [Bootstrap Hindsight and CI](README.md#manual-actions-and-first-access). Keep the PVE console
   and previous generations available. Build on CI with the new module included.
   For each [numbered CT](INFRA.md#hosts), confirm the static address and default
   route survive independently of DHCP. Stop if either depends on a lease.
2. Keep OmniRoute's lease until clients have moved. Confirm its static SSH key from CI
   and `/v1/models` from both clients (401 without credentials proves reachability only).
   Switch ROCm first; verify the gateway reaches 8080 from its static source.
   Switch pi-agent from CI (both catalogues and fence together); check `pi-seed`,
   `pi-catalog`, `pi-fence`, `sudo -u pi-runner pi-fence-check` and `coreapi`.
   Apply Hindsight's static networking and gateway URL. Verify authenticated inference from both clients
   and check external consumers before dispatching `deploy-omniroute.yml`.
3. Check gateway inference again. Move the remaining guests one at a time: PostgreSQL
   (check both databases and reconnect consumers), n8n, runner, Forgejo, then CI
   (stage and reboot each separately per README). Verify broker, Actions and runner registration. At **each** switch
   and reboot require one expected global IPv4 on eth0, the default route, no active
   dhcpcd, both resolvers, working DNS, new SSH and service connections. Resume jobs
   and automatic deployment only after verification.
4. On failure stop and restore the affected previous generation from the PVE console.
   For a gateway rollback restore its lease first and verify ownership by SSH key;
   never send credentials to a reassigned lease. Restore dependent clients, fence
   and ROCm allowlist together, recheck inference and reconcile the deployment revision
   before resuming automation.

### Next (ordered, 2026-12-13)

1. **The credential guard that replaced the assertion (2026-12-13).** A deploy from a revision
   that predated the sops migration pointed `coreapi.service` at `/var/lib/coreapi/token`, the
   0400 file the migration had deleted: the unit exited `243/CREDENTIALS` in a loop and the switch
   left the host half-applied. `coreapi`'s module now reads **one literal**,
   `/run/secrets/coreapi-token`, so no tree can point elsewhere; a `throw` was tried and removed,
   because reading `config.sops` from inside a module recurses. The assert-style check is therefore
   not in the build: it is the post-switch gate in `.forgejo/workflows/deploy-pi-agent.yml`, which
   waits 30 s for `coreapi` to be `active` and fails the job if not. Owed: the three commits
   (`255abbd`, `0314fef`, `8c7266e`) are local; push them and let the host take them.
2. **The n8n reply rules of the LLM-eval workflow.** The event door is active and M1 closed
   (2026-12-10); what the hand-patching note owed is the *forms* workflow: its live Code nodes were
   edited in the instance, and the source is `gen-core-workflows.js` (`coreapi.json` is a build
   artifact and never committed). Export the live workflow, fold the patches into the generator,
   regenerate, re-import.
3. **Before the loop is safe unattended:** the degeneration state is decided and not coded (circumstantial: Gemma 4 is the susceptible family, no deterministic repro); `prep`
   is manual per task (the event does not run it); any label change with `pi:approved` still set
   re-fires the phase; `pi:needs-human` does nothing visible (a Forgejo comment needs a credential).
4. **Nix poka-yoke — landed, nothing owed here.** The asserts are in `main` (`55eae9e`,
   `edf5856`) and the ROCm switch after them succeeded; the three `-ngl 99` the audit named are
   bench comments, not `cmd`.
5. **Later:** `v1.1.1` earns the bump with the same A/B; the Bonsai 9B grid winner `48:16:48` is
   not served (a tuning round); `ctx-ceiling.sh` has not run since the cut. No number from the
   cut v1.1.1 runs is quoted
   (`../llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-07.md`).

**The pi run host and the n8n nodes (planned 2026-12-06).** The order is session 10 of
`../PLAN.md`; this repository owns the `pi-runner` user, `pi-cage`, `pi-run`, the `coreapi` unit
and its port, the network policy on the run slice and the `ai-tests` pin. What is deployed is
read from the host (`readlink -f /run/current-system`), not from this file. The first real
`pi-run` (`t07`, k=1, `__G`) and a real
`POST /runs` that ended `done` in 76 s prove the whole path except the n8n side itself; Gate A
(`pi --version` over SSH) passes from the dev host.

What is still missing or open:
- **The gates.** Gate B1 is closed (the uid fence, 2026-12-09). Gate A2 rungs 2–3 are met on
  2026-12-10: rung 2 is `prep -refresh` plus one phase on harness `facf73b` (`exit 0`, 96 s,
  `handoff/plan.md`, `run.json` `stage=task state=done`, run `20261210T084411Z`), and rung 3 ran
  `systemd-run` (state with `MainPID`, a duplicate unit name refused, `journalctl` lines),
  `systemctl stop` and `--collect` (`LoadState=not-found`). Gate B3 is met by the 2026-12-08 CORE
  (96 rows through `pi-run`, 15 `OK`, `exit 0`); Gate B2 is met by `pi-fence-check` as `pi-runner`
  (gateway up on 20128, LAN and internet down) and by that CORE's absence of `ERR_API`. `piapi` is decided
  out (`../DECISIONS.md` 2026-12-08): `coreapi`'s `task` stage execs `pi-run`, and the service
  is on `.24` (last switch 2026-12-10 12:53).
- **`pi-run` writes one record and loads loop-police — landed and deployed; host check done
  2026-12-09.** Every run
  now leaves `runs/<slug>/run.json` in the `ai-tests/cmd/coreapi` `Run` shape
  (`{plan,run}`), manual or API, so the rows no longer depend on how the run was
  launched; `pi-loop-police` 1.14.1 is unpacked into the store and copied into each
  user's `~/.pi/agent/extensions/`, which `pi` discovers (the slice cannot reach npm),
  with `extensions` recorded in `meta.json`. The login user gets the same copy through
  `piCodingAgent.extensions`. Verified 2026-12-09: a manual `sudo pi-run` and a `POST /runs`
  leave the same `run.json` keys; a `loop-police:detection` still needs a degenerate session.
- **The n8n side is user-owned:** the credential and the workflows for both run APIs —
  `coreapi`'s are `../ai-tests/TASKS.md` items 11–12, benchapi's are
  `../llama-bench-runner/TASKS.md` items 9–10. `benchapi`'s 8098 stays reachable from n8n only
  by decision (`../DECISIONS.md` 2026-12-08), so `-benchapi-url` stays unset and the workflows
  serialise the two stages themselves.
- **The dev host's address is a DHCP lease (2026-12-14).** `:8080` now accepts `.11`, `.24`,
  `.32` and `.100` and nothing else, and `.100` is the laptop — the browser is the only UI for
  loading a model and reading its errors. Give it a DHCP reservation on the router (MAC → IP) so
  the lease cannot move; while it is a lease, something else may take `.100` and the UI stops
  loading while the factory keeps working. A second device that needs the UI gets its own line.
- **`#44`: verify the factory cutover before enabling the door and curator.**
  Check the pinned CLI and the SSH credential together as described in
  [Bringing it up](n8n/coreapi/README.md#bringing-it-up). See [ADR 0020](docs/adr/0020-factory-wiki-and-permissions.md).
- **`#82`: n8n has its own login (closed 2026-12-14).**
  At closure, sudoers allowed `pi-land` as root and `pi-land`, `test` and `sh` as `pi-land`.
  The factory key moved from `nixos-pi-agent` to `n8n`. Measured then as `n8n`: `pi-land`
  runs, while `cat /etc/shadow` and `id` as `pi-land` answer *a password is required*. One drift
  found on the way: a hand-written `~/.ssh/authorized_keys` dated 2026-12-10 still carried the key
  and sshd reads it before the managed file, so it was shredded — the managed file is the only
  source now, and that is a reason to distrust a second key file on any host.
- **A stray `*` directory under `/var/lib/pi-agent/work/` (2026-12-09).** The `tmpfiles` rules
  `D ${root}/work/*/work` and `d ${root}/work/*/tmp` created a literal directory named `*`, owned by
  root and 0755, when no task dir existed to match. Harmless today — nothing reads it — but it means
  the boot-time wipe and the 7-day age are written against a glob that may match nothing, so the
  rule to trust is `pi-run task` wiping `work/` per phase, not the boot pass. Fix or drop the two
  glob rules when that file is next touched.
- **Two n8n defects found while reading for it — both fixed in the tree, deploy owed.**
  `N8N_RUNNERS_TASK_BROKER_URI` points at `5679` since `ea87c57`; the auth token now reaches the
  runners through the `n8n-runner-auth-env` oneshot, which rewrites the decrypted yaml secret to
  `/run/n8n-runner-auth.env` in `KEY=value` shape for `environmentFiles` (the image has no
  `_FILE` support). Until the host applies it the runners still have no token. Both OCI images
  were `:stable` on two different hosts while n8n requires the runner image to match the main one:
  **pinned to one value since 2026-12-09** (`common/n8n-version.nix` → `2.38.7`, which is what both
  hosts were already running), so a bump is one line instead of two pulls that drift. Both hosts
  still need their own `nixos-rebuild switch`.
- **Owed (2026-12-11):** the host runs a `pi-land`/`pi-run` from before `ai-tests 22acb5b` (PR review
  sync, `comment -spec`, symlink refusals, token out of argv) and `c8a1962` (the `running` task
  record) and before `nixos-ci 4ff6c38` (that record); push both, bump `aiTestsRev`, dispatch
  `deploy-pi-agent`, then import the 101-node door.

**Gate B1: the slice filter was inert (measured 2026-12-06, read 2026-12-09); closed by the uid
fence.** The network policy was
`IPAddressDeny=any` on `pi-runner.slice`; the `iptables` chain, the
`pi-fence-check` verifier and the `ERR` trap were removed after three bugs — two in review and one
that stopped a deploy — because "one unit property" looked stronger than a chain. It was not: a unit
inside the slice reached `.11:8080` and `1.1.1.1:53`, the same properties on a plain service changed
nothing, and `bpftool feature probe` shows this unprivileged LXC can load no BPF program of any type.
The chain is back as `pi-fence.service`, keyed on the uid instead of the slice, with the three bugs
answered by design — reject before the jump, no trap to lie about the exit code, and a functional
check (a socket as the run user) instead of a grep of `iptables -S`. See item 1 above for what is
still owed: the dispatch.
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

1. ~~**Where `pi-run` and `piapi` live:**~~ **decided 2026-12-08** — in `ai-tests`, pinned and
   copied by `nixos-ci`, so a run quotes the revision it executed (`../DECISIONS.md`; `pi-land`
   is packaged the same way).
2. ~~**Whether `piapi` exists at all:**~~ **decided 2026-12-08 — no.** `coreapi`'s `task` stage
   execs `pi-run`; `piapi` returns only if gate A2 rung 3 proves `systemd-run` + `systemctl` +
   `journalctl` cannot carry state, cancel and log.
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

**What stands between `pi-run` and the remaining gates (2026-12-10).** Gate A, the pi-seed
flock fix, the harness pin, `pi-cage`, `coreapi`, the first real run, Gate B1 (12-09) and Gate A2
rungs 2–3 (12-10) are done; the harness is `e826317` and the CAS is deployed. Remaining:

1. **The n8n side** — activate the workflow and make its reply rules permanent. 8098 stays
   n8n-only by decision.
2. **Outside the gates:** a `loop-police:detection` needs a degenerate session, and `pi-land`'s
   land verb (push + PR) has not been exercised.

The factory's shape is decided (`../PLAN.md`, session 10, 2026-12-06): a phase is a new `pi`
session with `handoff/<phase>.md`, agents stop at the pull request, `pi-land` holds the scoped push
token outside the cage, and the human merges behind `pi:approved` while any agent may raise
`pi:needs-human`. For this repo the tree now carries: `pi-land` packaged from the ai-tests
pin with its own `pi-land` user and `/var/lib/pi-land` (token file still user-owned, 0400 by
hand), `/var/lib/pi-agent/work/` created 0770 for the task clones, and the loop-police
`HOOK_CMD` capture (`packages/pi-loop-capture` + `loop-police.json` beside the extension) —
packaged and live since the 2026-12-09 20:05 switch; the capture still needs a degenerate session
to fire. Still open: the Forgejo side of the loop —
which package the container runs (`n8n-nodes-forgejo` 0.2.0 has
**no** trigger node, so the receiver is n8n's `Webhook` node and the subscription must carry
`issue_label`/`pull_request_label`), plus the `needs-human`/`approved` label pair on each target
repo.

One finding of the 2026-12-06 review is closed: the OmniRoute key was rotated (user, 2026-12-09) and
needs nothing else.

- ~~**Rotate the OmniRoute key.**~~ `config/models.json` is public with `"apiKey": ""`, and
  `secrets/pi-agent.yaml` holds only `pi-api-key`; the old key is dead, so nothing in the history is
  live. No further rotation is owed.

**URGENT — DEPLOYED (2026-12-05 09:23 UTC), 13 BASE LOADS GREEN (09:39 UTC), INKLING OWED.**
The mount is now one directory per publisher and model, plus `_shared/` for the files more than one
entry needs, and the active model files point into it: the Inkling was the last one repointed and
now cites `ista-daslab-inkling-2-mini/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf`. All fifteen runtime paths
resolve on the host (`test -f`, 2026-12-05) and **the Inkling's download is complete** —
11,425,259,648 B, mtime 08:48:41 UTC, unchanged across the 08:57, 09:06 and 09:09 reads and
confirmed by the user — so the entry cites a finished file and its load is the owed experiment
(`../llama-bench-runner/measurements/validation-2026-12-05.md`).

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
  (`../llama-bench-runner/measurements/validation-2026-12-05.md`). A deploy restarts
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
    are present. Both Mellum versions ship separate Thinking and Instruct post-trained
    checkpoints: Instruct is not a request-level `enable_thinking` toggle, it answers directly
    without external CoT and suits low-latency work (small fixes, tool loops, subagents), while
    Thinking is the one for difficult multi-step debugging, planning and reasoning.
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

**The degeneration's cause is unidentified (noted 2026-12-07).** Detection exists —
`pi-loop-police` aborts the stream, trims the repetition and injects a recovery message, and
`loops.js` classes the row `blocked` — the cause does not. Three are possible and only two are
recoverable without a redeploy: (a) the garbage is in the client's history and every request
re-reads it, fixed in the client; (b) the slot's KV cache or a restored checkpoint is dirty, fixed
on the server; (c) the GGUF or the backend produces garbage while the weights are fine, and it
reproduces after a reload. The discriminator is one real case replayed four ways — same prompt
with `cache_prompt: false`, then after a slot erase, then after an unload, then a trivial prompt
at `temp 0` — and the first step that stops producing filler names the cause. No pass has run
yet, and nothing blocks it: the pass is one short battery on a healthy host, and `v1.1.0`
completed a 45-arm grid at `tg64` guards 24.99–25.44
(`../llama-bench-runner/measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-07.md`). Until the
cause exists no recovery is worth automating: the harness already unloads after a `TIMEOUT`
(`UNLOAD_URL`, a global `GET /unload`), and nothing unloads on degeneration. The second shape,
Gemma 4 12B, carries no filler at all — one max-token thinking turn — and its brake is the phase
cap, not the session; that detection gap is an `ai-tests/TASKS.md` item.

**An `ngram-mod` speedup has never been read in an agentic session.** The spec grids measure one
request at the deployed temperature; the entries that carry ngram serve agentic traffic, where the
prompt cache and the per-turn prompt length decide the win. It is a speculative-decoding
benchmark on the reference model, not a knob — `spec-decoding` owns the grid, and the entries
that would quote it are the ones already serving ngram.

## Open from the factory handoff (2026-12-08)

- **D7 — the `pi-land` Forgejo token scopes (user).** Repository write for issues and pull
  requests only; verify the exact scope names in Forgejo and do not reuse the deploy key.
- **Move the hand-held tokens into sops.** `coreapi`, `pi-land` and `benchapi` are 0400 files
  today; `docs/credentials.md` is the list and the migration target. The n8n API key already moved
  (secret `n8n_api_key`, 2026-12-13); it **expires 2027-01-11 23:00 UTC** and is recreated in the
  UI before then.
