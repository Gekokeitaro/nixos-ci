# AGENTS.md

Context guide and best practices for LLM agents working on this repository.

## Decision log

All architectural and design decisions are recorded in
[DECISIONS.md](./DECISIONS.md). **Agents must**:

1. **Read** `DECISIONS.md` before making changes to understand prior context.
2. **Record** a new decision whenever one is made (new pattern, dependency
   change, architectural choice, deprecation, etc.): date, context, decision,
   rationale. The log is frozen at its 300-line ceiling, so a decision taken now
   is written as the next numbered ADR under `docs/adr/`.
3. **Never consolidate or rewrite an accepted entry.** A later ADR supersedes an
   earlier one instead of editing it.

This repository keeps no state file. What is deployed is read from the host
(`readlink -f /run/current-system`), from `git log` and from the pins in the
configuration, because a hand-written record of it goes stale between deploys.
This file explains how the repo works. Addresses, ports, and service
dependencies live in [INFRA.md](./INFRA.md), and open work in
[TASKS.md](./TASKS.md).

## Documentation map

| Question | Document |
|---|---|
| How does the repo work? What are the rules? | `AGENTS.md` (this file) |
| What is deployed? | the host: `readlink -f /run/current-system`, `git log`, the pin in `configuration.nix` |
| What is still open here? | `TASKS.md` |
| Which host is at which address, with which ports and dependencies? | `INFRA.md` |
| Why was a decision made? | `DECISIONS.md` |
| How do I build, boot, or apply this host? | `hosts/<name>/README.md` |
| What must an agent know before touching this host? | `hosts/<name>/AGENTS.md` |

Volatile facts (addresses, ports, versions, model ids) have a single owner:
`INFRA.md` or the configuration file itself. Host documentation links to the
owner instead of copying the value.

## Project overview

Declarative NixOS configurations for building **LXC images** on Proxmox.
Includes a base host template and specialized hosts (e.g., llama-swap for
local LLM inference). All hosts share a common base with NVF (Neovim).

## Repository structure

```
.
├── flake.nix                  # Entry point. Defines nixosConfigurations.
├── flake.lock
├── AGENTS.md                  # This file. Agent context and best practices.
├── DECISIONS.md               # Decision log (see above).
├── docs/
│   └── adr/                   # Decisions taken after the log froze at 300 lines.
├── INFRA.md                   # Network and service inventory (addresses, ports).
├── TASKS.md                   # Open work; a task is deleted when it lands.
├── .forgejo/
│   └── workflows/
│       └── deploy-llamaswap.yml  # CI: deploy both llama-swap hosts.
├── common/
│   ├── default.nix            # Aggregates config/ and modules/ via imports.
│   ├── ssh-keys.nix           # Shared SSH public keys, named per key.
│   ├── base-packages.nix      # tree/git/curl/wget/magic-wormhole + extra.
│   ├── config/
│   │   └── default.nix        # LXC base: boot.isContainer, graphics, openssh, sudo…
│   ├── modules/
│   │   ├── default.nix        # Aggregates modules: nvf + sops-nix.
│   │   ├── nvf/
│   │   └── sops-nix/
│   └── secrets/
│       └── postgresql-shared.yaml  # Shared DB passwords (n8n, hindsight).
├── evals/                     # Trigger fixtures, one JSON per skill (see SKILLS.md).
├── hosts/
│   ├── llamaswap-lxc/         # llama-swap + llama-cpp (GPU)
│   │   ├── models/            # One .nix file per model; archived/ keeps dead ones.
│   │   └── packages/
│   │       └── llama-cpp/
│   │           └── default.nix  # Parameterized llama-cpp override (Vulkan/ROCm).
│   ├── nixos-pi-agent/        # pi-coding-agent sessions; inference via OmniRoute
│   │   ├── config/            # models.json, settings.json
│   │   ├── modules/
│   │   │   └── pi-coding-agent/
│   │   │       └── default.nix  # piCodingAgent module
│   │   ├── AGENTS.md
│   │   └── README.md
│   ├── nixos-ci/              # Dev machine + the Forgejo host runner
│   │   └── modules/
│   │       └── forgejo-runner.nix  # Runner `ci`: host label + deploy key.
│   ├── nixos-forgejo/         # Self-hosted Git forge (Forgejo, SQLite)
│   ├── nixos-calibre-wa/      # Calibre-Web-Automated + rclone pCloud
│   ├── nixos-n8n/             # n8n workflow automation (OCI + PostgreSQL)
│   ├── nixos-n8n-runner/      # n8n task runners (OCI)
│   ├── nixos-omniroute/       # OmniRoute AI gateway (OCI)
│   ├── nixos-postgresql/      # Central PostgreSQL + pgvector
│   └── nixos-hindsight/       # Hindsight data platform (OCI + LLM)
├── skills/
│   ├── model-files/           # Adding, renaming or archiving a model file.
│   └── sampling/              # Chain, samplers, penalties, DRY, reasoning budget.
└── utils/
    ├── update-llama-cpp.nix   # Script to update llama-cpp version/hash.
    └── update-llama-bench-runner.nix  # Script to bump the benchmark scripts pin.
```

## CI/CD and deployment

- Forgejo Actions runs on the `nixos-ci` host. Its `ci` runner uses the
  `host:host` label for deployment jobs.
- `.forgejo/workflows/deploy-llamaswap.yml` deploys **both** llama-swap hosts:
  - push to `main` → `nixos-rebuild switch` against `nixos-llamaswap-rocm`;
  - push to `llamaswap-rocm` → `nixos-rebuild test` (activates in the running
    system without making it the boot default; a reboot reverts it);
  - `workflow_dispatch` takes `target`: `rocm` (the default), `vulkan` or `both`.
    Vulkan **never** runs on a push; with `both`, the Vulkan job needs the ROCm
    job and refuses unless it ended `success`, so the bench cannot end on a
    different generation than production.
  - A **dispatch** refuses while a measurement is alive on its target host
    (`bench_model.sh`, `spec-bench.sh`, `rss-ladder.sh`, `ctx-ceiling.sh`,
    `llama-bench`): a switch restarts llama-swap and kills the run, so the job
    fails instead of interrupting it. A push cannot be guarded — hence the rule
    below.
  - The file declares no `schedule`; Forgejo mirrors the GitHub repository and
    syncs hourly, and that sync arrives as a push event, so the ROCm deploy also
    runs about once an hour. Consequence, and it outranks convenience: **never
    push `nixos-ci` while a measurement is running** — the deploy restarts
    llama-swap and kills the run.
  - **The file name is an API contract.** n8n dispatches it by name through
    `POST …/actions/workflows/deploy-llamaswap.yml/dispatches` with
    `{"ref":"main","inputs":{"target":"rocm"}}`; the endpoint has no numeric id,
    so renaming the file breaks that caller (ADR 0005).
- `.forgejo/workflows/deploy-omniroute.yml` deploys the gateway:
  - push to `main` touching `hosts/nixos-omniroute/`, `common/` or the flake →
    `nixos-rebuild switch` against `nixos-omniroute`; `workflow_dispatch` forces one.
  - It authenticates with the same sops deploy key, so that key had to be added to
    `hosts/nixos-omniroute/configuration.nix`. **A key cannot deploy itself**: until
    that host has been applied by hand once, the workflow fails with
    `Permission denied (publickey)`, and that is the bootstrap, not a broken job.
- The deploy key is the sops secret `deploy-key`; systemd exposes it to
  `forgejo-runner-ci` as a credential.
- Before building, the workflow runs `nix run .#update-llama-bench-runner`, which
  points `llamaBenchRunner` at the runner repository's published `main` (see
  `DECISIONS.md`). That change is not committed: the deployed pin can be ahead of
  the committed one and the job log is its record.
- Only `nixos-llamaswap-rocm` and `nixos-omniroute` deploy on a push. The Vulkan
  host deploys only when dispatched, and the rest of the hosts are applied by hand.
  A push to `main` is therefore a production action: do not push configuration that
  is not ready to deploy.
- `.forgejo/workflows/deploy-postgresql.yml` is **dispatch only**, like `deploy-n8n.yml`:
  a switch restarts PostgreSQL, which drops every connection n8n and Hindsight hold. It
  verifies `pg_isready` and that both databases still exist before it reports success. The
  host's `configuration.nix` authorises the deploy key; until that file has been applied
  there once by hand the job says so and stops, because a key cannot deploy itself.

## Nix conventions

### General style

- **Formatter**: Nix code uses `alejandra` formatting (no trailing commas, no
  unnecessary `with`, aligned attributes).
- **Comment language**: English. Inline comments are written in English.
- **`let … in`**: prefer `let` at the beginning of the module to define local
  variables before the main attrset.
- **`lib`**: obtained from `pkgs.lib` in files that receive `pkgs` as an
  argument (not as a NixOS module input).

### Module pattern

- `common/default.nix` **aggregates** subdirectories with
  `imports = [./config ./modules];`.
- Each subdirectory exposes a `default.nix` as its entry point.
- Modules in `common/` apply to **all** hosts.

### Hosts

- Each host lives in `hosts/<name>/configuration.nix`.
- All hosts import `../../common` as their base.
- Host-specific parameters are passed via `specialArgs` in `flake.nix`
  (e.g., `isLlamacppRocm`, `hostName`).
- `?` is used for default values in module arguments
  (`isLlamacppRocm ? false`).
- `nixos-llamaswap-vulkan` and `nixos-llamaswap-rocm` share
  `hosts/llamaswap-lxc/configuration.nix`; only `specialArgs` differ.
  `hostName` has no default there and is mandatory.

### Packages (overrides)

- Host-specific packages live in `hosts/<name>/packages/<name>/default.nix`.
- They are consumed with `import ./packages/<name> {inherit pkgs ...;}`
  from the host, **not** as an overlay or as flake `packages`.
- For heavy overrides, use the pattern
  `(pkgs.package.override { … }).overrideAttrs (oldAttrs: { … })`.
- Versions and hashes are defined as `let` variables at the top of the file.

### "Flakes aren't real" philosophy

- **Thin Wrapper**: `flake.nix` must remain a very thin wrapper containing only inputs declarations and top-level schema mapping outputs.
- **No Inline Logic**: Any package definition, complex NixOS module, custom helper, development script, or shell declaration must NOT live inside `flake.nix`.
- **Modularity**: Move all logic to dedicated Nix files (e.g., under `packages/` or `utils/`) and import them into `flake.nix`. This preserves cross-compilation compatibility, clean parameterization, and makes evaluation logic testable outside of flakes.

## Rules for modifications

### Adding a new host

1. Create `hosts/<name>/configuration.nix`.
2. Import `../../common` in the `imports`.
3. Define user, SSH keys, packages, and `system.stateVersion`.
4. Add the corresponding `nixosConfiguration` in `flake.nix`.
5. Add the host to `INFRA.md` (role, address, ports, dependencies).
6. Create `hosts/<name>/README.md` with build instructions and
   `hosts/<name>/AGENTS.md` with the agent-facing invariants (purpose,
   interfaces, secrets, constraints, modification guide).
7. For host-specific modules, create `hosts/<name>/modules/<name>/default.nix` and import it from `configuration.nix`.

### Adding a new shared module

1. Create `common/modules/<name>/default.nix`.
2. Add `./name` to the `imports` array in `common/modules/default.nix`.

## Constraints

- **Scope of a session: only `hosts/llamaswap-lxc/` is touched**, plus
  `.gitattributes` and `utils/update-llama-cpp.nix`; everything else is reported,
  not fixed.
- **`models.json` is not a source of truth.** `pi` fetches its ids from OmniRoute
  through a plugin, so a new llama-swap entry does not reach `pi`, and cannot be
  measured, until OmniRoute re-discovers the provider and the snapshot is
  refreshed by hand. See `hosts/nixos-omniroute/AGENTS.md`.
- **All LXC containers are unprivileged.** Never assume root-level access to
  host devices or privileged cgroup operations. Proxmox must explicitly grant
  device access (e.g., `/dev/dri`) via the LXC config file.
- **`boot.isContainer = true`**: all hosts are LXC containers, not VMs.
  Do not include bootloader or hardware configuration.
- **`systemd.suppressedSystemUnits`**: unnecessary units in containers are
  suppressed (`dev-mqueue.mount`, `sys-kernel-debug.mount`,
  `sys-fs-fuse-connections.mount`).
- **Hardened SSH**: password auth and kbd-interactive are disabled. Public
  keys only.
- **`nixpkgs` follows `nixos-unstable`**: dependencies use the unstable
  channel.
- **`nvf.inputs.nixpkgs.follows`**: nvf shares the same nixpkgs as the flake
  to avoid duplication.
- **Configuration files do not travel to the image**: after creating the
  container, you must re-clone or recreate the configuration inside it.
  Immediately after starting the container for the first time, run `nix-channel --update`.

## Critical rules

- **NEVER run `nix`, `nix-build`, `nix-shell`, `nixos-rebuild`, or any Nix
  CLI command on the dev machine.** The dev machine has no `nix` installed: the
  limit is the missing binary, not the operating system, so this repository is
  edited from any OS while building and switching happen on the hosts. These
  commands are unavailable on the dev machine and will fail there. Validate a
  change by reading and reasoning about the Nix expressions only.
- **All containers are unprivileged.** Never add configuration that requires
  privileged LXC features. GPU and device access must go through Proxmox's
  unprivileged device passthrough (`lxc.cgroup2.devices.allow`).

## Commit messages

Subjects follow `TAG - imperative subject`, with the tags already used by the
history: `FEATURE`, `FIX`, `REFACTOR`, `DOCS`, `CHORE`. Only these five exist;
`CI`, `UTILS` and `WIP` are retired.
Never invent a tag and never omit it. Git-generated `Merge` or `Revert` subjects
are exempt. A `.githooks/commit-msg` hook in the workspace root enforces this.

## Skills

Owned by this repository, in `skills/<id>/SKILL.md` with the long detail in
`references/` beside it and the trigger fixtures in `evals/<id>.json`. The
workspace root lists `nixos-ci/skills` in `opencode.json`, so OpenCode discovers
them.

| Skill | Use when | Owns |
|---|---|---|
| `model-files` | adding, renaming or archiving a model under `hosts/llamaswap-lxc/models/` | the file signature, the `git add` flakes require, `/models/`, the speculative preset attribute, archiving, the add-model checklist |
| `sampling` | changing the sampler chain or the filters of a model | the two places, the chain order and defaults, each sampler, the penalties, DRY, the reasoning budget, the `--spec-*` flags |

Load the `caveman` skill at the start of every session (`skill` tool, id `caveman`).
