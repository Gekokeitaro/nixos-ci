# INFRA.md — network and service inventory

> Canonical source for host addresses, exposed ports, and service
> dependencies. Update this file when a host moves or a port changes. Host
> documentation links here instead of repeating addresses. Open work lives in
> the Forgejo issues of `AumetraTheWitch/nixos-homelab`; architecture and rules
> live in [AGENTS.md](./AGENTS.md).
> This repository keeps no state file: what is deployed is read from the host
> (`readlink -f /run/current-system`), from `git log`, and from the pins in the
> configuration.

Inventory checked 2026-12-06. CTIDs and static IPv4 checked 2026-12-15
against ZFS and the Proxmox `eth0.network` files (Hindsight: 2026-12-16). A dash in CTID means
unverified; only numbered rows opt in to [ADR 0015](docs/adr/0015-pve-static-ipv4.md).

## Hosts

| Host | CTID | Role | Address | Inbound ports | Depends on |
|---|---|---|---|---|---|
| `nixos-ci` | 107 | Build host + Forgejo runners | `192.168.18.10` | none | `nixos-forgejo` (`192.168.18.31:3000`) |
| `nixos-forgejo` | 301 | Forgejo + Actions | `192.168.18.31` | 3000 | none |
| `nixos-radiance` | 112 | [Manual Radiance evaluation](hosts/nixos-radiance/README.md) | `192.168.18.12` | 22, 8000 (loopback only) | Proxmox KFD + render node, read-only `/models` mount |
| `nixos-llamaswap-rocm` | 111 | llama-swap + llama.cpp (ROCm) | `192.168.18.11` | 8080, 8098 | Proxmox GPU passthrough; 8098 is `benchapi` (reachable only from `192.168.18.22`, i.e. n8n) |
| `nixos-omniroute` | 302 | OmniRoute AI gateway | `192.168.18.32` | 20128 | `nixos-llamaswap-rocm` (8080) |
| `nixos-hindsight` | 109 | Hindsight data platform | `192.168.18.19` | 8888, 9999 | OmniRoute, PostgreSQL |
| `nixos-n8n` | 202 | n8n automation | `192.168.18.22` | 5678, 5679 | PostgreSQL |
| `nixos-n8n-runner` | 222 | n8n task runners | `192.168.18.23` | 20128 | `nixos-n8n` (`192.168.18.22:5679`) |
| `nixos-postgresql` | 901 | PostgreSQL + pgvector | `192.168.18.91` | 5432 | none |
| `nixos-pi-agent` | 224 | `pi` coding agent + `coreapi` run host | `192.168.18.24` | 8097 | OmniRoute (`192.168.18.32:20128`); 8097 is `coreapi` (reachable only from `192.168.18.22`, i.e. n8n) |
| `nixos-calibre-web-auto` | — | Calibre-Web-Automated + rclone | `192.168.18.21` | 8083 | pCloud, `/dev/fuse` |

`—` means the address or port is not recorded in the repository. Read it from
Proxmox or the host's network configuration and add it here once known.

**The `nixos-ci` repository has two names.** On GitHub it is `Gekokeitaro/nixos-ci`;
Forgejo at `.31` hosts a pull mirror of it under `aumetrathewitch/nixos-homelab`. The
Actions workflows, the runner registration and the URL n8n dispatches all address the
Forgejo name, so a change that only exists on GitHub does not reach the runner until
the mirror syncs (measured 2026-11-29: a guard fix pushed at 20:52 was still absent at
21:31 and ran as the old file).

Forcing the sync is one API call — the programmatic equivalent of **Synchronize Now**
in the mirror settings (issue #20). From the workspace root, with the token of
`token.temp` (never print it):

```bash
TOKEN=$(awk '!/^#/ && NF { print; exit }' token.temp | tr -d '\r\n')
curl -fsS -X POST -H "Authorization: token $TOKEN" \
  http://192.168.18.31:3000/api/v1/repos/AumetraTheWitch/nixos-homelab/mirror-sync
```

The call answers 200 with an empty body. Verify before dispatching a workflow
change that the two `main` heads match — the Forgejo head via
`GET …/api/v1/repos/AumetraTheWitch/nixos-homelab/branches/main` against
`https://api.github.com/repos/Gekokeitaro/nixos-ci/branches/main`.

## Private database pilot (#76)

Target, pending activation: Proxmox adds `eth1` on `10.10.0.0/24` without a
gateway. CT 202 (`10.10.0.22`) connects to CT 901 (`10.10.0.91:5432`) for
`n8n` only. Keep the table's `eth0` addresses for SSH, default routes, webhooks,
broker and rollback. PostgreSQL accepts LAN connections only from n8n, Hindsight
and CI backups, each from its listed static address. No Podman subnet grant.

Follow the [workspace runbook](../docs/runbooks/76-private-network.md) and
[guest switch order](hosts/nixos-postgresql/README.md#private-database-pilot).

## Service dependencies

- `nixos-ci` → `nixos-forgejo`: runner registration and Actions.
- `nixos-hindsight` → `nixos-omniroute`: LLM provider (`/v1`).
- `nixos-hindsight` → `nixos-postgresql`: database `hindsight` with pgvector.
- `nixos-n8n` → `nixos-postgresql`: database `n8n`.
- `nixos-n8n-runner` → `nixos-n8n`: task broker (`5679`).
- `nixos-n8n` → `nixos-llamaswap-rocm`: `benchapi` on 8098 (tuning API; reachable only from 192.168.18.22).
- `benchapi` → `llama-swap` on 8080: `/running` probe for the occupancy gate.
- `nixos-n8n` → `nixos-pi-agent`: `coreapi` on 8097 (battery-run API; reachable only from 192.168.18.22).
- `coreapi` → `llama-swap` on 8080: `/running`, `/unload` and the models' `/slots` for the occupancy gate.
- `nixos-pi-agent` → `nixos-omniroute`: LLM provider (`/v1`).
- `nixos-calibre-web-auto` → pCloud via rclone/FUSE.

## Change checklist

When an address or port changes:

1. Update this file.
2. Update the matching Nix configuration (SSH aliases, runner URLs,
   PostgreSQL `authentication`, OCI env, or `models.json`).
3. Deploy, then read the generation the deploy produced
   (`readlink -f /run/current-system`) instead of writing it down here.
4. Search for the old value in the repository; do not leave stale copies in
   host docs or READMEs.
