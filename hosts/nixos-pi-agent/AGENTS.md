# AGENTS.md — nixos-pi-agent

Context guide for LLM agents working on the `nixos-pi-agent` host.

## Purpose

Coding-agent session host. Runs the `pi-coding-agent` tool, which sends
inference to an OpenAI-compatible endpoint served by `nixos-omniroute`. The
`nixos-n8n` key is authorized, so n8n can SSH in and launch sessions.

It is also the closed run host: the evaluation battery runs here as `pi-runner`,
over a copy of `ai-tests/battery` seeded from a pinned revision, with its network
fenced to OmniRoute by uid (`modules/pi-runner/`). Address: [INFRA.md](../../INFRA.md).

## Services & ports

No service of our own listens. `sshd` answers on 22, which is how n8n and the dev
host reach the host. `piapi` (8094, `POST /runs` and a polled `GET`) is planned and
not written: session 10 of `../../PLAN.md` decides how a run is launched before the
argv exists.

The agent connects outbound to OmniRoute at the endpoint listed in
[INFRA.md](../../INFRA.md) (`v1` OpenAI-compatible). The `pi-runner` uid may reach
that one destination and nothing else, loopback aside; the rule is
the `pi-runner-net` unit, not the input firewall.

## Dependencies

- `pi-coding-agent` Nix package, wrapped via `environment.systemPackages`.
- `nixos-omniroute` (`192.168.18.28:20128` in [INFRA.md](../../INFRA.md)) as the inference backend.
- `nodejs`, `ripgrep`, and `fd` — runtime dependencies added to the wrapped
  `pi` binary's `PATH`. `pi` is wrapped, not the shell: `run.sh` checks
  `command -v node` in a shell of its own, so `nodejs` is also a user package.
- `util-linux` — `flock`, which is what makes `run.sh`'s one-run-at-a-time lock
  real; without it on `PATH` the lock is skipped in silence.
- `bubblewrap` — `bwrap`, which is what `GUARD=1` runs. Without it a run can only be
  `GUARD=0`, and a `__U` folder is a debug artefact, never a baseline.
- `ai-tests` pinned by revision in `configuration.nix` (`builtins.fetchGit`, no
  hash): `battery/` from that checkout is the harness the runs execute, and the
  revision a run used is what its `meta.json` quotes.
- `config/models.json` — provider and model catalog.
- `config/settings.json` — runtime defaults and npm packages.

## Secrets

`config/models.json` still contains the OmniRoute key in clear, and that is the
working state: the host runs on it until the encrypted file exists. Do not copy
the key into documentation or logs.

sops-nix is **wired and off**. The flake imports `sops-nix.nixosModules.sops` so the
options evaluate, and `modules/pi-coding-agent` declares `useSops` and `sopsFile`
(the age key is sops-nix's own `sops.age.keyFile`). Flipping `useSops = true` stops
symlinking the catalog and renders it instead from one secret, `pi-agent/models.json`,
at `~/.pi/agent/models.json` 0400. To finish the move: write the age key at
`sops.age.keyFile` (0400), put the whole
`models.json` under that key in `secrets/pi-agent.yaml`, then flip the option and
rotate the key, which is in this repository's history.

## Special config

- `piCodingAgent.enable = true` in `configuration.nix`.
- `modelsPath = ./config/models.json`; `settingsPath = ./config/settings.json`;
  `extensions = []` (no extension files are symlinked).
- `models.json`: one provider named `llama-swap` whose `baseUrl` points to
  OmniRoute (`192.168.18.28:20128` in [INFRA.md](../../INFRA.md)) with a single
  slash. The API is `openai-completions`. Four live ids, each capped below the
  window its model file serves: a `contextWindow` larger than the server's makes
  `pi` plan a prompt that cannot be sent.

  **Every id is capped at 65536 (decided 2026-12-06), and the cap is below the
  served window on purpose.** The server still serves 163840 and 262144; the
  catalog is what `pi` compacts against, so a wider window there defers the
  compaction longer than any run needs, and a session that grows to fill it loses
  the early turns anyway. 65536 is the ceiling, not a reading of the server:
  - `llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL` (65536; serves 163840)
  - `llamacpp/Unsloth Gemma 4 12B QAT UD Q4_K_XL` (65536; serves 262144)
  - `llamacpp/David AU Qwen3.8 27B TBrill 50X RI GSQ RCO IQ3_XXS mtp` (65536; serves 65536)
  - `llamacpp/Ukisai Swift 1.5 Qwen3.8 27B GSQ RCO IQ3_XXS mtp` (65536; serves 65536)

  The catalog lists the bare ids; a run passes any client id `pi` accepts,
  role variants included, so `--model "llamacpp/…:implementer"` needs no entry.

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
- `settings.json`: `theme = "dark"`, `defaultProvider = "llama-swap"`,
  `defaultModel = "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL"` (the reference),
  `defaultThinkingLevel = "medium"`, and npm `packages` (`pi-skills`,
  `pi-powerline-footer`, `@luxusai/pi-hindsight`, `pi-web-access`).
- The module wraps `pi` with `NPM_CONFIG_PREFIX=~/.pi/agent/npm/`,
  `PI_SKIP_VERSION_CHECK=1`, and `PI_TELEMETRY=0`.
- `systemd.tmpfiles.rules` creates `~/.pi/agent/` directories, symlinks
  `models.json`, and copies `settings.json`; `pi-agent-sync` copies settings on
  boot.
- User `nixos-pi-agent` with `extraGroups = ["wheel"]` and four SSH keys
  (PopOS OCT 2024, NixOS-CI MAY 2026, nixos-n8n SEP 2026, and the dev host's
  `pablo.bugarin.camara@gmail.com`).
- `piRunner.enable = true`: the `pi-runner` system account (no shell, no key),
  `/var/lib/pi-agent/{runs,harness}`, `/run/pi-agent/run.lock`, the harness
  seed from the pinned checkout (`battery/runs` is a symlink to `../runs`, because
  a store path is read-only and `run.sh` writes beside itself), and the uid fence
  `pi-runner-net`.
- `nix.settings.trusted-users = ["nixos-pi-agent"]` and experimental features
  (`nix-command`, `flakes`).

## Constraints

- Unprivileged LXC (no privileged features).
- SSH keys must be present in `configuration.nix` before building the image or
  remote deployment will fail.
- The agent depends on OmniRoute at `192.168.18.28:20128` in [INFRA.md](../../INFRA.md); if it moves, update
  `config/models.json`.
- The API key is plaintext in `models.json`; the sops path is prepared and off.
- The `ai-tests` pin still owes its hash: `configuration.nix` carries
  `pkgs.lib.fakeHash` until it is read on a machine with `nix`, so this host does
  not build yet. The commands are under "Update the harness pin" below.
- The uid fence is checked structurally at boot (`pi-fence-check`) and by effect only at
  gate B2: as `pi-runner`, `192.168.18.28:20128` must answer and no other destination
  may. It **fails closed**, and that is a rule, not a hope: the reject is installed
  before the jump that applies it, an `ERR` trap reduces the chain to that single
  reject when any step fails, and the verifier runs with that trap still armed — a
  fence that does not install or does not verify leaves the uid with no network at
  all, instead of the LAN. Read it in one line with `pi-fence-check`, or as the
  `pi-runner-net` unit.
- Every unit that starts a battery must carry `Requires=pi-runner-net.service`,
  `After=pi-runner-net.service`, `ExecStartPre=pi-fence-check` **and** the cgroup belt
  `IPAddressDeny=any` with `IPAddressAllow=192.168.18.28`. The first three stop the unit
  when the fence fails, so the host has no service rather than an open network; the last
  two hold even when `iptables` cannot install anything at all, because they are kernel
  cgroup filters and need no firewall. A transient `systemd-run` run (rung 3) takes the
  same two as `-p`.
- The automatic deployment workflow only covers `nixos-llamaswap-rocm`; this
  host is applied manually.

## Modification guide

### Change the endpoint or models

1. Edit `config/models.json` with the new provider URL and model list.
2. Re-apply: `nixos-rebuild switch --flake .#nixos-pi-agent`.

### Change defaults

Edit `config/settings.json` (`defaultModel`, `defaultThinkingLevel`, `theme`,
`packages`). The module copies this file into `~/.pi/agent/settings.json` on
boot.

### Add a file-based extension

1. Put the extension file under `hosts/nixos-pi-agent/` (create a directory if
   you want to keep them together).
2. Add its path to `piCodingAgent.extensions` in `configuration.nix`.
3. Re-apply the configuration.

### Install runtime packages

Add them to the `packages` array in `config/settings.json`. The module sets
`NPM_CONFIG_PREFIX` so `pi` installs them under `~/.pi/agent/npm/`.

### Update the harness pin

`aiTests` in `configuration.nix` is `pkgs.fetchgit`: a revision and an SRI hash.
Paste both, never one of them, and keep `fetchSubmodules = false` — it is what the
hash was taken over. On a machine with `nix`, without building:

```bash
nix run nixpkgs#nix-prefetch-git -- \
  --url https://gitlab.com/Gekokeitaro/ai-tasks-tests.git \
  --rev <40 hex chars> --quiet | jq -r .hash
```

The fallback is the build itself: leave `hash = pkgs.lib.fakeHash`, run the switch
on this host, and Nix answers `got: sha256-…` in the hash-mismatch error. The value
is identical; the only cost is one failed build.

A new harness revision is a new `rev` with its own hash, never a branch: the
revision is what a run's `meta.json` quotes, so the two runs of one battery stay
comparable.

## Skills

Load the `caveman` skill at the start of every session (`skill` tool, id `caveman`).
