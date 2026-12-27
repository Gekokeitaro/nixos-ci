# AGENTS.md — nixos-pi-agent

Context guide for LLM agents working on the `nixos-pi-agent` host.

## Purpose

Coding-agent session host. Runs the `pi-coding-agent` tool, which sends
inference to an OpenAI-compatible endpoint served by `nixos-omniroute`. The
factory starts phases through coreapi and uses SSH for `pi-land`.

It is also the closed run host: the evaluation battery runs here as `pi-runner`,
over a copy of `ai-tests/battery` seeded from a pinned revision, fenced by a
netfilter chain keyed on that uid — to OmniRoute alone (`modules/pi-runner/`).
The slice is where a run lives, not what fences it: gate B1 measured the cgroup
filter it used to carry to be inert on this LXC (2026-12-09).
Address: [INFRA.md](../../INFRA.md).

## Services & ports

`sshd` answers on 22, which is how n8n and the dev host reach the host.
`coreapi` listens on **8097**, reachable only from `192.168.18.22` (n8n): the
run API (`cmd/coreapi` from the `ai-tests` pin) that starts a battery through
`pi-run`. It is packaged by `modules/coreapi/` and `packages/coreapi/`; its
token is the sops secret `coreapi-token`, loaded with
`LoadCredential` from `/run/secrets/coreapi-token` (0400, root). Port ownership: [INFRA.md](../../INFRA.md).

The agent connects outbound to OmniRoute at the endpoint listed in
[INFRA.md](../../INFRA.md) (`v1` OpenAI-compatible). The `pi-runner` uid reaches
that one address on 20128 and loopback, nothing else: `pi-fence.service` holds an
`OUTPUT` chain keyed on `-m owner --uid-owner pi-runner`, and `pi-fence-check`
proves it with a socket. A cgroup filter (`IPAddressDeny`) does not work here —
this unprivileged LXC can load no BPF program (gate B1, 2026-12-09).

## Dependencies

- `pi-coding-agent` Nix package, wrapped via `environment.systemPackages`.
- [`nixos-omniroute`](../../INFRA.md) as the inference backend.
- `nodejs`, `ripgrep`, and `fd` — runtime dependencies added to the wrapped
  `pi` binary's `PATH`. `pi` is wrapped, not the shell: `run.sh` checks
  `command -v node` in a shell of its own, so `nodejs` is also a user package.
- `util-linux` — `flock`, which is what makes `run.sh`'s one-run-at-a-time lock
  real; without it on `PATH` the lock is skipped in silence.
- `bubblewrap` — `bwrap`, which is what `GUARD=1` runs. Without it a run can only be
  `GUARD=0`, and a `__U` folder is a debug artefact, never a baseline.
- **`GUARD=1` needs `GUARD_PI=/run/current-system/sw/bin/pi`.**
  `ai-tests/battery/bin/pi-guard` takes the real binary from `GUARD_PI` and defaults to
  `$HOME/.local/bin/pi`; `pi-runner`'s `$HOME` is `/var/lib/pi-agent`, which has no `.local/bin`,
  so a guarded run without it died before the first prompt. Since 2026-12-06 it resolves
  `GUARD_PI` → `pi` on `PATH` → that default, so the requirement is that the process `PATH`
  reaches `pi`: a systemd unit gets `defaultPath`, which has no `pi` in it. `pi-run` exports that
  `PATH` itself, so nothing has to be set per call. The same guard mounts `$HOME/.pi/agent` as an
  overlay, which is the directory `pi-seed` fills.
- `git` — t29 builds its fixture repository inside `work/`.
- `pi-cage` — the `GUARD=1` cage as a command of its own: `battery/bin/pi-guard` from
  the pinned harness plus the three writable dirs (`work/`, `sessions/`, `tmp/`)
  defaulted under `/var/lib/pi-agent/cage`, so everything else stays read-only and
  `$HOME/.pi/agent` is overlaid onto a tmpfs. Gate B1 probes it as
  `sudo -u pi-runner pi-cage pi --version`; `PI_CAGE_ROOT` moves the whole cage.
- `pi-loop-police` — the loop detector `loops.js` classifies as `blocked`. The run user
  cannot reach npm through the fence, so `packages/pi-loop-police` unpacks the npm
  tarball into the store (no dependencies, no build) and `piRunner.extensions` /
  `piCodingAgent.extensions` copy it into each user's `~/.pi/agent/extensions/`,
  the directory `pi` discovers on start. No `-e` flag and no npm install.
  `packages/pi-loop-capture` is the `HOOK_CMD` that config sets
  (`loop-police.json` lands beside the extension through the same lists): per
  detection it appends the payload to `loop-events.jsonl` beside the session
  and snapshots the session file before the recovery rewrite, both inside the
  cage's writable `sessions/`.
- `pi-write-guard` — the write/edit path-containment extension; refuses
  `write`/`edit` targets outside the `SANDBOX_*` dirs the cage exports; inert
  when none is set (login user); fails open on internal errors because the cage
  is the boundary; runner-only.
- `pi-land` — the only actor allowed to push a factory phase (`cmd/pi-land`
  from the same ai-tests pin). A CLI on PATH, not a service: the `pi-land`
  system user owns `/var/lib/pi-land` (sops installs `pi-land-token` as `token`, 0400)
  and joins `pi-runner` for the task clones under
  `/var/lib/pi-agent/work/` (0770). Its verbs: `prep` lays out a task dir,
  the default lands a phase, `sync` pulls an issue/PR thread into the task
  dir as `issue.md`/`pr.md`, `comment` posts a file back onto it, and `issue`
  opens a new issue from a file the phase wrote (first line the title) — the
  split gesture, since the cage cannot reach Forgejo.
- `ai-tests` pinned by revision and SRI in `configuration.nix` (`pkgs.fetchgit`) and
  packaged by `packages/ai-tests-harness` into `battery/` plus the `node_modules`
  (`jsdom`, `@earendil-works/pi-ai`) that `run.sh` resolves through `NODE_PATH`, with
  `REVISION` baked in and `runs` linked to `/var/lib/pi-agent/runs`. `pi-seed` copies
  `battery/` and `node_modules/` into the harness at boot, and the revision a run used
  is what its `meta.json` quotes.
- `config/models.json` — provider and model catalog.
- `config/settings.json` — runtime defaults and npm packages.

## Secrets

`config/models.json` carries no key: its `apiKey` is `""`, and the only copy is in
`secrets/pi-agent.yaml` under `pi-api-key`. Do not copy the key into documentation or
logs, and do not add one back to the catalog.

sops is **always on**, with no plaintext alternative to select. The flake imports
`sops-nix.nixosModules.sops`, `modules/pi-coding-agent` declares the secret at
`/run/secrets/pi-api-key` (0400, root) and asserts that the host has an age key —
`sops.age.keyFile`, set in `configuration.nix` to `/var/lib/sops/age/keys.txt`. Two
services splice the key back in at boot: `pi-catalog` writes the login user's
`~/.pi/agent/models.json` 0400 and `pi-seed` writes `pi-runner`'s. Editing a model is
editing `config/models.json` and switching; editing the key is `sops` on that file.
What is still pending is rotating the OmniRoute key (tracked in the Forgejo
issues of `AumetraTheWitch/nixos-homelab`).

## Special config

- `piCodingAgent.enable = true` in `configuration.nix`.
- `modelsPath = ./config/models.json`; `settingsPath = ./config/settings.json`.
  `piCodingAgent.extensions` is the login user's list of extension files, copied to
  `~/.pi/agent/extensions/` on boot; `piRunner.extensions` does the same for the run user.
- `models.json`: one provider named `llama-swap` whose `baseUrl` points to
  [OmniRoute](../../INFRA.md) with a single
  slash. The API is `openai-completions`. The catalogue carries every base id plus the role
  variants the server advertises (53 ids today), each capped below the window its model file
  serves: a `contextWindow` larger than the server's makes `pi` plan a prompt that cannot be
  sent. It is generated from the served `/v1/models` with
  `node utils/gen-pi-catalog.js <url>`; the base list in the file owns order, flags and windows.

  **Every id is capped at 65536 (decided 2026-12-06), and the cap is below the
  served window on purpose.** The server still serves 163840 and 262144; the
  catalog is what `pi` compacts against, so a wider window there defers the
  compaction longer than any run needs, and a session that grows to fill it loses
  the early turns anyway. 65536 is the ceiling, not a reading of the server:
  - `llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL` (65536; serves 163840)
  - `llamacpp/Unsloth Gemma 4 12B QAT UD Q4_K_XL` (65536; serves 262144)
  - `llamacpp/David AU Qwen3.8 27B TBrill 50X RI GSQ RCO IQ3_XXS mtp` (65536; serves 65536)
  - `llamacpp/Ukisai Swift 1.5 Qwen3.8 27B GSQ RCO IQ3_XXS mtp` (65536; serves 65536)

  The catalogue lists the bare ids **and** their role variants (generated, see above): pi 1.7.0
  answered `Model "…:implementer" not found` for the 35B even with its base listed (2026-12-10),
  so the variant is an exact entry instead of relying on the fallback. The generated entries copy
  the base's `contextWindow` and `reasoning`, which is the cap the fallback intended; `pi-run` and
  `coreapi` still compare the id before the colon.

  **Why a variant still gets the 64k cap (read in `pi`'s source, 2026-12-06).** A variant is not
  a catalog entry and never was: `--model "…:implementer"` misses the exact lookup, `implementer`
  is not a thinking level, and `resolveCliModel` (`packages/coding-agent/src/core/model-resolver.ts`)
  falls back to `buildFallbackModel`, which returns `{...baseModel, id: modelText}`. `baseModel`
  is `providerModels[0]` — the provider's **first entry in this file** — because `llamacpp` has no
  entry in `defaultModelPerProvider`. So every role variant copies the window of the first model
  here, and the cap reaches them only while that entry is at or below 65536.
  **The invariant: the first entry is the template for every variant, so it stays at the cap.**
  It is the reference 9B, first on purpose; moving it or widening it moves every variant with it.
  `pi` also prints `Model "…:implementer" not found for provider "llama-swap". Using custom model
  id.` on stderr for each such run — that warning is the mechanism working, not a failure.

  **The gateway does resolve the suffix, so the fallback invents nothing (measured 2026-12-06).**
  `192.168.18.28:20128` lists 64 ids under `llamacpp/`, **50 of them with a suffix**, and each of the
  four models above exposes the bare id plus `implementer`, `instruct`, `integrator`, `planner`,
  `reviewer` and `supervisor`; `llama-swap` on `192.168.18.11:8080` serves the same 50 presets
  without the prefix. `pi` forwards the string untouched and only fails to find it in its own table,
  so the copy changes the metadata `pi` carries and never which model answers: the sampling still
  comes from the preset the gateway matches. The warning is therefore no evidence that a suffix
  exists — an undeclared one comes back as the server's 400, not as a client-side refusal.
- `settings.json`: `theme = "dark"`, `defaultProvider = "llama-swap"`,
  `defaultModel = "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL"` (the reference),
  `defaultThinkingLevel = "medium"`, and npm `packages` (`pi-skills`,
  `pi-powerline-footer`, `@luxusai/pi-hindsight`, `pi-web-access`).
- The module wraps `pi` with `NPM_CONFIG_PREFIX=~/.pi/agent/npm/`,
  `PI_SKIP_VERSION_CHECK=1`, and `PI_TELEMETRY=0`.
- `systemd.tmpfiles.rules` creates `~/.pi/`, `~/.pi/agent/`, and `~/.pi/agent/npm` directories;
  `pi-catalog` renders `~/.pi/agent/models.json` 0400 at boot, and `pi-agent-sync` copies
  `settings.json` on boot.
- `nixos-pi-agent` belongs to `wheel`. Its legacy `nixosN8nSep2026` key still grants
  administrative access. Keep the factory credential on the separate `n8n` account.
- `piRunner.enable = true`: the `pi-runner` system account (no shell, no key),
  `/var/lib/pi-agent/{runs,harness,.pi/agent}`, `/run/pi-agent/run.lock`, the `pi-seed`
  unit that copies `battery/` and `node_modules/` from the packaged pin (`battery/runs` is a symlink to
  `/var/lib/pi-agent/runs`, because a store path is read-only and `run.sh` writes beside itself) and copies
  the catalog and settings into the run user's own `~/.pi/agent`, and the network policy the
  `pi-runner` slice carries. `piRunner.harnessRev` is the pin as a value: the seed writes it to
  `battery/REVISION` beside `run.sh` — `ROOT` there is `battery/`, so the file has to sit inside it —
  and `pi-run` records it in every `meta.json`, because the seeded tree has no   `.git`. `pi-run` itself is installed by this module (see *Run a battery*). The seed refuses to
  replace the harness while a battery holds `/run/pi-agent/run.lock`: a pin change waits for the run
  to end instead of swapping the tree under it.
- `coreapi.enable = true`: the `coreapi` system user (no shell, no key), the unit on
  8097 (`-addr 0.0.0.0:8097`, iptables accept from `192.168.18.22` only),
  `/var/lib/coreapi/{,runs}` and the `coreapi-token` credential. Its plans exec
  `pi-run` through a `pi-run` wrapper on the unit's PATH that calls
  `sudo -n /run/current-system/sw/bin/pi-run`; the one sudoers rule names that
  command as root, `NOPASSWD`, for the `coreapi` user only. `coreapi` joins the
  `pi-runner` group so the slug gate can rename finished `runs/<slug>` folders
  aside inside `/var/lib/pi-agent/runs` (0770). The catalogue is the model ids
  of `config/models.json`, rendered to a `-catalog-file`; `-benchapi-url` is
  unset while 8098's reachability from this host is an open decision.
- `nix.settings.trusted-users = ["nixos-pi-agent"]` and experimental features
  (`nix-command`, `flakes`).

## Constraints

- Unprivileged LXC (no privileged features).
- SSH keys must be present in `configuration.nix` before building the image or
  remote deployment will fail.
- When [OmniRoute](../../INFRA.md) moves, update `config/models.json` and
  `piRunner.gateway` together.
- **Refresh `pi`'s catalogue before any run** (`pi update --models`, `/omni sync`): an id absent
  from the gateway's snapshot cannot be addressed, and the snapshot expires after 60 minutes.
- The API key lives in sops and nowhere else. `secrets/pi-agent.yaml` holds one flat value,
  `pi-api-key`, declared by `modules/pi-coding-agent` at `/run/secrets/pi-api-key`; the age key that
  unlocks it is at `/var/lib/sops/age/keys.txt`, and the module asserts at evaluation that the host
  has one.
- `config/models.json` is public and carries `"apiKey": ""`: a model is added by editing that file
  and switching, with no sops round-trip, and two services put the key back in — `pi-catalog` for the
  login user's `~/.pi/agent/models.json` and `pi-seed` for `pi-runner`'s. Both call one script,
  `modules/catalog`'s `pi-render-catalog SOURCE SETTINGS OWNER GROUP DEST`, which keeps the checks in
  one place: the secret is not empty, the catalog has `llama-swap`, and what landed parses, has the
  provider `settings.json` names and an `apiKey` with a length. A rotation restarts both.
- **A run inherits the slice, and `pi-run` is the only thing that puts it there.** It re-execs
  itself with `systemd-run --slice=pi-runner --uid=pi-runner --pipe --wait --collect`, so the
  privileged part is one line and the rejecting half is the script: outside the slice and not
  root, it refuses; inside the slice as anything but `pi-runner`, it refuses. The lock at
  `/run/pi-agent/run.lock` is its too: `run.sh` only takes an `flock` on fd 9 if the caller opened
  it, so two runs in parallel are the caller's bug, not the slice's.
- **The network fence is a netfilter chain keyed on the run uid**, and it is the only fence: the
  slice property that preceded it (`IPAddressDeny`/`IPAddressAllow`) was measured inert on
  2026-12-09 by gate B1 — this unprivileged LXC can load no BPF program at all (`bpftool feature
  probe`: `cgroup_skb` NOT available), so it never enforced anything. `pi-fence.service`
  (`modules/pi-runner/`) owns an `OUTPUT` chain `PI-RUNNER-OUT` reached by
  `-m owner --uid-owner pi-runner`, holding two accepts (loopback, and
  `${piRunner.gateway}:20128/tcp`) above a single `REJECT`, plus `PI-RUNNER-OUT6` in `ip6tables` —
  this container has no global v6 but it still has `fe80::/64` on `eth0`, so the L2 neighbours the v4
  chain closes are reachable over v6 without it. Consequences that matter when editing
  it: it covers every process of that uid, `bwrap` children included, and also a
  `sudo -u pi-runner` started *outside* the slice, which the slice property never did; it matches
  the port as well, so the gateway answers on 20128 alone; and it is installed by a unit, so a
  reboot drops it until the unit runs.
- **Replies are allowed before the allowlist, and that line is the fence's most load-bearing one.**
  `-m owner` matches the uid of the socket a packet comes from, so a *response* to a connection the
  uid accepted travels the same chain. Without `-m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`
  first, a fenced service answers nobody from the LAN — measured 2026-12-09: `coreapi` timed out for
  n8n at `.24:8097` while `curl` from the host itself returned 200, because loopback is allowed and
  hid the fault. The unit asserts the rule with `-C` on both families.
- **Fail closed by order, and verified by a socket — do not "improve" either.** The chain holds its
  reject before anything jumps to it, so a half-finished install leaves the uid closed; the jump
  goes in before the accepts, so a dead install leaves a closed door that `pi-fence-check` turns
  into a failed unit. `pi-fence-check` opens connections as the run user and reads the answers: the
  gateway must answer on 20128 and not on 22 (a rule that allowed the whole address would pass a
  port-blind check), `192.168.18.11:8080` and `1.1.1.1:53` must not, and `127.0.0.1:22` and `::1:22`
  must (that is what proves the accepts sit above the reject and that the v6 chain left loopback
  alone). The loopback target is the host's own `sshd`, so the unit orders after it and a host whose
  `sshd` is down cannot start a run. IPv6 has no socket probe — with no global address there is no
  destination that answers — so the unit asserts `PI-RUNNER-OUT6` and its jump with `ip6tables -C`,
  which matches the rule rather than its printed spelling. A verifier that greps
  `iptables -S` is what broke the previous fence once: iptables appends `--reject-with`, the
  "missing rule" fired the armed trap, the chain closed and a deploy stopped at status 4. `pi-run`
  runs the same check before it starts anything and refuses without it.
- **Two uids are fenced beside the run user, and the same unit owns their chains.** `coreapi` parses
  untrusted HTTP and calls llama-swap's `/running` for the occupancy gate, so `PI-FENCE-coreapi`
  allows `192.168.18.11:8080` and nothing else; `pi-land` parses untrusted repo text and pushes to
  Forgejo, so `PI-FENCE-pi-land` allows `192.168.18.31:3000` and nothing else. `piRunner.extraFences`
  in `configuration.nix` carries the list, each entry gets the same v4+v6 shape and its own probe as
  that uid (its one allowed `address:port` must answer, `1.1.1.1:53` must not), and a wrong address
  fails the unit instead of leaving the uid open. `coreapi.service` **requires** `pi-fence`: a fence
  that did not install keeps the API down rather than serving a blind occupancy gate that answers
  202 over a running battery. What these chains do not cover: a hostname. The rules match addresses,
  and DNS is closed, so a `pi-land -repo https://<name>/…` needs its IP (or a resolver added here).
- The slice is still the run's home, but no longer a boundary: it groups the run so the lock and the
  record have one owner, and `pi-run` checks its own cgroup (`--slice=pi-runner`, hyphen or `\x2d`)
  instead of trusting the caller. A `systemd-run` without the slice is fenced by the uid anyway,
  which is why the slice stopped being load-bearing.
- `.forgejo/workflows/deploy-pi-agent.yml` deploys this host, and **only by dispatch**: it has no
  `push` trigger, because the switch restarts `pi-seed` and, when this module changes, the slice a
  battery lives in. It refuses while a `pi-run-*` unit is active, and verifies after the switch that
  `pi-seed` is active, that `pi-fence` is `active`, and that `sudo -n -u pi-runner pi-fence-check`
  passes. A key cannot authorise itself, so the first deployment of this host is manual, from the
  parent repository.
- **Build on `nixos-ci`, never on this host.** The LXC has 16 GiB and a direct `nixos-rebuild` died
  with SIGKILL while building `ai-tests-harness`'s `pnpmDeps` (2026-12-11). The workflow already
  builds remotely (`--target-host`); a manual deploy does the same from `.10` with the runner's
  deploy key, so the host only receives store paths and activates them. A switch that starts
  building here is a mistake, not a slow host.

## Modification guide

### Run a battery

```bash
sudo pi-run --model "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL" -t t07 -k 1
sudo pi-run --model "<client id>" -t planner --guard 0
sudo pi-run --model "<client id>" -t t28 --max-runtime 7200
```

`--model` is `pi-run`'s own flag and it is passed on **positionally**, because `run.sh` reads the
model as `$1` and rejects anything starting with a dash. Everything that is not `--guard` or
`--max-runtime` goes to `battery/run.sh` unchanged — including its own `--timeout`, which is the
per-test ceiling (900 s by default) and not this. `pi-run`

1. refuses outside `pi-runner.slice` unless it is root, and re-execs itself inside it when it is
   (`systemd-run --slice=pi-runner --uid=pi-runner --pipe --wait --collect`, so the exit code comes
   back and the console stays attached);
2. sets `PATH` and `HOME` itself, with `pi`, `node`, `flock`, `bwrap`, `git`, `jq`,
   `ripgrep` and `fd` named in the module, and the two `PI_*` variables the login user's wrapper sets
   (`PI_TELEMETRY=0`, `PI_SKIP_VERSION_CHECK=1`), because the run gets the raw package: telemetry
   would reach for an address the fence denies, and a version check that cannot connect is a delay
   before the first token that reads as a slow model;
3. checks the seeded harness — `-f` on the files `run.sh` sources, `-x` on `bin/pi-guard`, because
   git records that file `100644` and the store serves it `0444`;
4. refuses a `--model` the catalog under `~/.pi/agent/models.json` does not list, naming the ids it
   has: a typo there otherwise takes the lock and shows up as `ERR_API` on the first row, minutes
   later, which reads as a gateway fault. A catalog it cannot read at all is refused too, pointing
   at `pi-seed`: skipping that would hand the battery a `pi` with no provider;
5. takes `/run/pi-agent/run.lock` on **fd 9** and leaves it open for the whole battery, so a second
   run is refused with exit 2 instead of breaking `run.sh`'s own `flock`;
6. writes `meta/<stamp>/meta.json` (`running` first, then `finished`/`died` with the exit code) and
   tees the console to `meta/<stamp>/console.log`, then passes `GUARD` down to the battery. With
   `--max-runtime` it wraps the battery in `timeout(1)` and sets the unit's `RuntimeMaxSec` a minute
   above it, so the inner kill normally wins and the row still closes; `meta.json` records
   `max_runtime` and `max_runtime_hit`, the latter from exit 124 only. `max_runtime_until` says when
   the cap was due, and it is the only field that explains a meta left at `running`: the unit's
   backstop kills this shell with the rest of the cgroup, so nothing is written after the battery and
   an `exit_code` of `143` is a battery that exited on a signal, never a cap. `elapsed_s` is there to
   make that reading arithmetic instead of a guess. It also records `unit` and `cgroup`, so a
   run started without a cap can be stopped from its own record — `systemctl stop <unit in meta.json>`
   — instead of hunting the name in `systemctl list-units`. `extensions` records the extension
   files seeded into the agent dir, and `pi_extra` a caller's extra `pi` flags;
7. writes `runs/<slug>/run.json` beside the rows in the `ai-tests/cmd/coreapi` `Run` shape
   (`{plan,run}`), parsing the closing `verdict:` line the same way coreapi does, so a manual run
   and an API run leave the same keys. `meta.json` stays the launcher's own record.

### Run a factory task

```bash
sudo pi-run task --task sandbox --phase implement --role implementer \
  --model "llamacpp/<client id>" --issue 3 --max-runtime 3600
```

`pi-run task` is the factory's executor (`handoff-factory.md` §3, coreapi's `task` stage):
one phase of one task in the same slice, the same `/run/pi-agent/run.lock` and the same
cage as a battery — there is no `run.sh` and no verdict line. The task dir is
`/var/lib/pi-agent/work/<task>/`, laid out once by `sudo pi-land prep -task <id> -repo <url>`
(`pi-land`'s `prep` verb, outside the slice so the run's policy does not reach it and because the
land step is a privileged actor, not a run):
`clone/` (the repo on branch `task/<task>`, read-only inside the cage), `work/` (what the phase
authors; `pi-land` applies it onto the clone), `handoff/` (the phase's document, the fourth
writable cage dir via `SANDBOX_HANDOFF`), `sessions/`, `tmp/`, `artifacts/` (per-run wiki
snapshots) and an optional `brief.md` the prep step deposits — it is appended to the prompt, which is
how the issue's acceptance criteria reach a cage with no Forgejo route. `pi-land sync -task <id> -n
<N>` refreshes the live conversation into `issue.md` (issue thread) or `pr.md` (PR thread incl.
review comments) — bounded to the newest 30 comments with the full thread beside it as `*-full.md` —
also appended to the prompt; `pi-land comment -task <id> -n <N> -file handoff/<phase>.md` carries a
phase's handoff back onto the thread.

`pi-run task` requires an existing task directory and `clone/`. It creates missing scratch and
handoff directories and rejects symlinks in those paths. It validates `--run-id` when supplied.
After `pi` exits, `pi-run`
checks that the handoff (default `handoff/<phase>.md`) and, except for `curate`, a non-empty regular
`work/wiki.md` exist. After exit 0, missing, blank, symlinked or directory documents fail with exit 4. A
`BLOCKED.md` question (regular non-empty file) fails with exit 5 and takes priority; degeneration
records `degenerated` — the console's truncation sentence, or a phase the cap closed (124/137)
while its session had been silent for 600 s or more with a tool result as the last event: the
unflushed turn, one thinking turn that pi never closed, so the session holds no trace of it and
`loops.js` reads `unclear` (issue #28, the Gemma shape). A phase the cap closes (124/137) **after** both documents are on disk is
`done` with exit 0; otherwise it stays `failed` with its original exit. A keepalive completion with incomplete documents
retries once, first resetting scratch and the current handoff so the second attempt cannot reuse
stale files. On success `pi-run` atomically copies the wiki to `artifacts/<run-id>/wiki.md`
(0750 dirs, 0640 file) under the lock before the next run resets `work/`; a failed or duplicate
snapshot name fails with exit 6. Manual runs without `--run-id` use `manual-<utc>-<pid>`. It writes
`run.json` (stage `task`, verdict/result null) into the task dir and prints `pi-run: degenerated:
<reason>` to the console when the state is `degenerated`, so `coreapi` records the same state
instead of `failed`. Under the lock, before pi starts,
`work/` is emptied and the current handoff removed: `work/` is per-phase scratch, and a file a dead
phase left behind must not ride into the next phase's land. The same scratch is bounded
at the filesystem level by `systemd.tmpfiles.rules`: `work/<task>/work` empties on every
boot, `work/<task>/tmp` ages out after 7 days, and a whole task dir ages out after 90 —
`clone/`, `sessions/` and an unpublished `handoff/` die with it, so anything still wanted
belongs on the Forgejo thread before then.
The unit is `pi-task-<run id>` when `--run-id` is passed (coreapi appends its minted id) and
`pi-task-<utc>-<pid>` otherwise; `meta/<stamp>/meta.json` records the task fields. To read a
phase's session for degeneration afterwards:
`node /var/lib/pi-agent/harness/battery/loops.js -s /var/lib/pi-agent/work/<task>/sessions`
prints one class per `.jsonl` — the dir mixes every phase's logs, so each file is its own row.

**The phase prompts are shell inside a Nix indented string.** A shell expansion is written
`''${var}`; a bare `${var}` is Nix interpolation, and the build dies with `undefined variable` at
evaluation — a dispatch that never reaches the host (2026-12-11, the wiki sentence). `$var` without
braces is safe. There is no `nix` on the dev host, so this is caught by the dispatch, not by a test:
read the line you added as Nix before pushing.

### The curator

`--role curator` with `--phase curate` is the one phase that is not a task: it maintains the wiki's
four durable pages (`Architecture`, `How to Run`, `Decisions`, `Glossary`) and never a task page.
The cage still has no network, so the pages reach it as files: `pi-land wiki -task curator -export
wiki` writes them into `$task_dir/wiki/` — a sibling of `work/`, because `pi-run` empties `work/`
under its lock before the phase starts — and the phase writes the pages it changes under
`$task_dir/work/wiki/`. The door publishes each one with `pi-land wiki -page <Title> -file
work/wiki/<Title>.md`. It runs only while the factory is idle (no running or queued run, no open
issue with `pi:plan` or `pi:approved`), has no issue and no branch, and decides nothing: a decision
is appended, a replaced one is marked `Superseded by`, and a page past its review date gets a
`Review due` line. Use the [Forgejo HTTP endpoint](../../INFRA.md) for `prep -repair`.

### Operating the factory from n8n

n8n uses two interfaces on this host:

- **coreapi on 8097** (firewall: `192.168.18.22` only, bearer token the sops secret
  `coreapi-token`): `POST /runs` with `{"stage":"task","knobs":{…}}`
  launches a phase — knobs `task`, `phase`, `role`, `client_id`, `issue`,
  `timeout`; `GET /runs/{id}` polls it. This is the only way a phase starts.
- **SSH as `n8n`** (key `n8n factory DEC 2026`): sudoers allows `n8n` to run
  `/run/current-system/sw/bin/pi-land prep *` as **root** and the same binary with any arguments
  as **`pi-land`**. It grants no shell or standalone file commands. Every read check goes
  through `pi-land inspect -task <id> -item <item>` (returns `yes`/`no` or the blocked question);
  notifications go through `pi-land notify` with message on stdin; labels go through `pi-land
  labels -action needs-human|remove-plan|remove-approval|clear-factory`. `n8n` authenticates to
  Forgejo inside `pi-land`; no token travels in SSH commands.
  **Two users, on purpose:** `prep` runs as root — it clones and then chowns the task tree to
  `pi-land`/`pi-runner` so the cage can write — and every verb that touches the clone afterwards
  (`sync`, `comment`, the land, wiki, labels) runs **as `pi-land`**: git refuses a repository owned
  by another user (`detected dubious ownership`), so `sudo pi-land sync` fails where `sudo -u
  pi-land pi-land sync` works.

The order a task lives by, as n8n commands:

```bash
sudo pi-land prep -task <id> -repo http://<forgejo>/<owner>/<repo> -brief <criteria.md>
sudo -u pi-land pi-land inspect -task <id> -item clone   # yes|no; work/SPEC.md etc.
sudo -u pi-land pi-land sync  -task <id> -n <issue-or-pr>   # refresh issue.md/pr.md
curl -X POST http://127.0.0.1:8097/runs …                   # or the .22 address, stage task
sudo -u pi-land pi-land comment -task <id> -n <N> -file handoff/<phase>.md
sudo -u pi-land pi-land -task <id> -clone /var/lib/pi-agent/work/<id>/clone -phase <phase> \
  -branch task/<id> -issue <N> -forgejo http://<forgejo>/api/v1
# add -reopen only when the branch's last PR was closed unmerged and a new one is wanted
```

A failed plan or build calls `pi-land notify` (message over stdin, bounded non-empty) and `pi-land labels
-action needs-human`; `inspect`/`notify` failures do not skip the remaining notice or the label, and
the node exits non-zero. A failed `supervise` closes its own claim and sends a sanitised reply
on the original thread, skipping the blocked question and labels.
`pi:cancel` uses the `N8N to CoreAPI` HTTP credential with a 45 s timeout,
validates each reply body, aggregates one comment matched by run id, and ignores comments authored by
`pi-bot` to avoid recursive cancellation notices.

`prep` once per task (`-refresh` rewrites `brief.md` only, `-repair` re-clones a corrupt
`clone/`); `sync` before every
phase that should see new comments; `comment` whenever a handoff should reach the
thread; the land verb last, after the run reports `done`.

The rows land wherever `run.sh` decides (`runs/<model>…`), not beside the meta: naming a run's folder
needs a harness that can be told where to write, and that run id is decided with the pin bump, not
before it. `run.json` records the `slug` the rows landed in; `meta.json` records no `out`, and its
`harness_rev` and the console remain how a run is identified.

`meta/` is aged at 90 days by `tmpfiles` (`systemd-tmpfiles-clean.timer`, so it runs daily, not at
boot): a run folder older than that is deleted with its console, **while the rows that run wrote
stay under `runs/`**. An old `runs/<model>…` folder can therefore outlive the console that explains
it, so a result quoted after three months has its `batches.tsv` and no log behind it.

Exit 2 means it did not start (lock held, no model, harness missing); the verdict of a run that did
start is in its `res.tsv`, never in the exit code.

### Change the endpoint or models

1. Edit `config/models.json` and match `piRunner.gateway` to the provider address.
2. Deploy from CI and verify `pi-fence-check` as `pi-runner`.

### Change defaults

Edit `config/settings.json` (`defaultModel`, `defaultThinkingLevel`, `theme`,
`packages`). The module copies this file into `~/.pi/agent/settings.json` on
boot.

### Add an extension

The run user has a declarative path: package the extension under `packages/` and add the
file to `piRunner.extensions` (or `piCodingAgent.extensions` for the login user); the
module copies it into `~/.pi/agent/extensions/`, which `pi` discovers on every start
(`pi-loop-police` is the first one). A store path is required because the slice cannot
reach npm. A package in the `packages` list of `settings.json` still works for the login
user, and a file copied by hand into `~/.pi/agent/extensions/` survives rebuilds because
it lives in the user's home but is declared nowhere.

### Install runtime packages

Add them to the `packages` array in `config/settings.json`. The module sets
`NPM_CONFIG_PREFIX` so `pi` installs them under `~/.pi/agent/npm/`.

### Update the harness pin

`aiTests` is `pkgs.fetchgit`, defined in `ai-tests-pin.nix`: a revision and an SRI hash.
Paste both, never one of them, and keep `fetchSubmodules = false` — it is what the
hash was taken over. On a machine with `nix`, without building:

```bash
nix run nixpkgs#nix-prefetch-git -- \
  --url https://gitlab.com/Gekokeitaro/ai-tasks-tests.git \
  --rev <40 hex chars> --quiet | jq -r .hash
```

The fallback is the build itself: leave `hash = pkgs.lib.fakeHash`, run the switch
on this host, and Nix answers `got: sha256-…` in the hash-mismatch error. The value
is identical; the only cost is one failed build. `nix run .#update-ai-tests` does
the same bump for the `aiTests` pin (rev in `ai-tests-pin.nix`, hash in its fetchgit
block); it also reminds that the pinned commits must be pushed to GitLab first,
and that `ai-tests-harness`'s `pnpmDeps` hash needs the same treatment.

A new harness revision is a new `rev` with its own hash, never a branch: the
revision is what a run's `meta.json` quotes, so the two runs of one battery stay
comparable. The pin must exist on GitLab before `fetchgit` can see it. The
`ai-tests-harness` package carries a second hash of its own — `pnpmDeps`, also
`pkgs.lib.fakeHash` until built — which the same build-on-a-nix-machine rule fills:
the mismatch error prints it. The `deploy-pi-agent` workflow does that step itself:
when `update-ai-tests` stops because `pnpm-lock.yaml` changed, it builds the flake package
`.#ai-tests-harness` with `fakeHash`, reads the `got:` SRI from the error and writes
it into `default.nix` before the switch. The change is still
uncommitted; commit the pin and the two hashes from the job log afterwards.

## Skills

Load the `caveman` skill at the start of every session (`skill` tool, id `caveman`).
