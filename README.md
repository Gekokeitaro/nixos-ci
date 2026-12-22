# NixOS LXC

> Repository for building, deploying, and updating NixOS LXC images for my
> homelab on Proxmox. Host addresses, ports, and dependencies live in
> [INFRA.md](INFRA.md).

## Hosts

| Host                                                  | Description                                                  |
| ----------------------------------------------------- | ------------------------------------------------------------ |
| [nixos-ci](hosts/nixos-ci/)                           | Dev machine + Forgejo runners and automatic ROCm deploy      |
| [nixos-forgejo](hosts/nixos-forgejo/)                 | Self-hosted Git forge (Forgejo)                              |
| [nixos-llamaswap-rocm](hosts/llamaswap-lxc/)              | Local LLM inference via llama-swap + llama-cpp (ROCm)   |
| [nixos-calibre-web-auto](hosts/nixos-calibre-wa/)     | Calibre-Web-Automated + pCloud library                       |
| [nixos-n8n](hosts/nixos-n8n/)                         | n8n workflow automation (OCI + PostgreSQL)                   |
| [nixos-n8n-runner](hosts/nixos-n8n-runner/)           | n8n external task runners (OCI)                              |
| [nixos-omniroute](hosts/nixos-omniroute/)             | OmniRoute AI gateway (OCI)                                   |
| [nixos-postgresql](hosts/nixos-postgresql/)           | Central PostgreSQL + pgvector                                |
| [nixos-hindsight](hosts/nixos-hindsight/)             | Hindsight data platform (OCI + LLM)                          |
| [nixos-pi-agent](hosts/nixos-pi-agent/)               | `pi` coding-agent sessions backed by OmniRoute               |

> [!NOTE]
> All LXC images include NVF (Neovim) as the text editor.

## Working on this repo

Edit this repo from any OS. What the development machine lacks is the `nix`
binary, not an operating system: `nix`, `nix-build`, `nix-shell` and
`nixos-rebuild` are not installed there. Building and switching happen on the
hosts; validate a change by reading the expressions.

Three documents carry the rest, one question each: `AGENTS.md` the rules,
`DECISIONS.md` why a choice was made, and `INFRA.md` the addresses and ports.
Open work lives in the Forgejo issues of `AumetraTheWitch/nixos-homelab`.
What is deployed is read from the host, not
written down: `readlink -f /run/current-system` and `git log` are the record.

Two procedures are skills, read the same way by a person or an agent:

- [`skills/model-files/SKILL.md`](skills/model-files/SKILL.md) — create, rename or
  archive a model entry. Entries are one file per model in
  `hosts/llamaswap-lxc/models/`.
- [`skills/sampling/SKILL.md`](skills/sampling/SKILL.md) — the sampler chain and
  the filters that go with it.

A change reaches the model host only through a push to `main`; see
[CI/CD](#cicd) below.

What is still open is in the Forgejo issues of `AumetraTheWitch/nixos-homelab`
(`area/*` says the repo).

## CI/CD

`.forgejo/workflows/deploy-llamaswap.yml` runs on the `ci` runner on
`nixos-ci`:

- push to `main` → `nixos-rebuild switch` against `nixos-llamaswap-rocm`;
- push to `llamaswap-rocm` → `nixos-rebuild test` (activates the new
  configuration in the running system without making it the boot default, so a
  reboot reverts it).

The deployment key is the sops secret `deploy-key`. A push to `main` is a
production action.

### Manual Actions and first access

Dispatch `deploy-<host>.yml` from the reviewed `main` revision in the Forgejo
mirror. For [static LXC networking](docs/adr/0015-pve-static-ipv4.md), verify the
address and default route independently of DHCP. Before retiring a gateway lease,
check external consumers and authenticated inference from pi-agent and Hindsight.

**Bootstrap Hindsight and CI once, before their first dispatch.** The runner
is a dynamic user, not root. Verify each SSH host key against its PVE console.
As `nixos-hindsight` on Hindsight and `nixos-ci` on CI, from an existing
operator session, append only the public `deployRunner` value from
`common/ssh-keys.nix` (no Nix quotes or semicolon) as one line in
`~/.ssh/authorized_keys`. Create `~/.ssh` with mode 700 and the file with
mode 600 if absent; preserve existing keys. Check `sudo -n true`. The job
checks SSH with the systemd credential and noninteractive sudo before building.
Forgejo already declares the key for backups. Never copy the private credential.
After activation, remove just the temporary line and verify runner access again.

- `deploy-hindsight.yml` switches immediately. Green requires the expected
  running generation and HTTP 200 on `/health`; verify inference separately.
- `deploy-forgejo.yml` and `deploy-ci.yml` **stage only**. Drain jobs, keep
  the PVE console open and record the old system profile. Stage Forgejo first.
  Wait for the final job result. Compare `readlink -f /nix/var/nix/profiles/system`
  with the logged generation before rebooting that CT manually. A failed stage
  can still change the boot profile: inspect it before any restart; restore
  the previous generation with `sudo nixos-rebuild boot --rollback` if changed.
  After reboot require `readlink -f /run/current-system` to match the logged
  path, `systemctl is-active forgejo` on Forgejo and a working Actions page.
  Check the runner is online and completes a `check.yml` dispatch. Only then
  repeat for CI, checking `systemctl is-active forgejo-runner-ci` there and
  another successful `check.yml`. If activation fails, roll back from the
  console and reboot before proceeding.

## Manual deployment workflow

### 1. SSH keys (mandatory)

SSH public keys **must** be defined in the host's `configuration.nix` before
generating the image. Without them, remote deployment will fail.

### 2. Generate the LXC image

```bash
nixos-rebuild build-image --image-variant lxc --flake .#<host>
```

This creates a `result` symlink pointing to a `.tar.gz` in the Nix store. Import
that tarball into Proxmox as an LXC template, then create and start the
container.

### 3. Apply configuration remotely

Once the container is running and reachable via SSH:

```bash
nixos-rebuild switch --flake .#<host> --target-host <user>@<ip> --elevate=sudo
```

> [!CAUTION]
> Applying the config of the wrong host can brick the container. `nixos-rebuild`
> recompiles the entire system based on the selected `configuration.nix`. If the
> target system differs (wrong hostname, missing hardware, different packages),
> you may lose SSH access with no way to recover except rebuilding.

### Other commands

| Command                                 | Description                       |
| --------------------------------------- | --------------------------------- |
| `nix flake show .`                      | List all available flake outputs  |
| `nixos-rebuild switch --flake .#<host>` | Apply config to the local machine |

> [!NOTE]
> `build-image` produces a tarball that includes the applied configuration but
> **not** the NixOS config files themselves. Any future `nixos-rebuild switch`
> inside the container will use whatever configuration was baked into the image
> until you re-clone or recreate the config files.
