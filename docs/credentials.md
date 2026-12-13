# Credentials that live outside sops

Hand-managed secrets on the hosts. Paths only, never values. Each is `0400` and owned by the
user or root named below. The goal is to move every one of these into sops; the age keys are
the exception, because they are what unlocks sops.

| Secret | Host | Path | Owner | Consumed by | Migration |
|---|---|---|---|---|---|
| `coreapi` bearer | `nixos-pi-agent` | `/var/lib/coreapi/token` | root | `coreapi` unit, `LoadCredential` | sops |
| `pi-land` Forgejo token | `nixos-pi-agent` | `/var/lib/pi-land/token` | `pi-land` | `pi-land` CLI (push, PR, wiki) | sops |
| `benchapi` bearer | `nixos-llamaswap-rocm` | `/var/lib/benchapi/token` | root | `benchapi` unit, `LoadCredential` | sops |
| **n8n API key** (new) | `nixos-n8n` | `/var/lib/n8n/api-key` | root | the `n8n-import` oneshot | sops, after the probe |
| sops age key | `nixos-pi-agent` | `/var/lib/sops/age/keys.txt` | root | sops-nix | not migratable |
| sops age key | `nixos-ci` | `/home/nixos-ci/.config/sops/age/keys.txt` | `nixos-ci` | sops-nix | not migratable |
| sops age key | `nixos-n8n` | `/home/nixos-n8n/.config/sops/age/keys.txt` | `nixos-n8n` | sops-nix | not migratable |
| sops age key | `nixos-n8n-runner` | `/home/nixos-n8n-runner/.config/sops/age/keys.txt` | `nixos-n8n-runner` | sops-nix | not migratable |
| sops age key | `nixos-postgresql` | `/home/nixos-postgresql/.config/sops/age/keys.txt` | `nixos-postgresql` | sops-nix | not migratable |
| sops age key | `nixos-hindsight` | `/home/nixos-hindsight/.config/sops/age/keys.txt` | `nixos-hindsight` | sops-nix | not migratable |
| sops age key | `nixos-calibre-wa` | `/home/nixos-calibre-web-auto/.config/sops/age/keys.txt` | `nixos-calibre-web-auto` | sops-nix | not migratable |

Two files are `0400` but are not credentials of their own: the rendered `~/.pi/agent/models.json`
(login user) and `/var/lib/pi-agent/.pi/agent/models.json` (`pi-runner`) both carry a copy of the
`pi-api-key` that sops writes at `/run/secrets/pi-api-key`. They are generated at boot by
`pi-catalog` and `pi-seed`; never edit them by hand.

The Forgejo `deploy-key` is not in this list: it is a sops secret injected as a systemd
credential (`/run/credentials/forgejo-runner-ci.service/deploykey`), not a hand-written file.

## The n8n API key

Created once in the n8n UI (*Settings → n8n API*) with the minimum scopes
`workflow:list, workflow:read, workflow:update, workflow:activate` (add `workflow:create` only
for a bootstrap). Stored on the host with:

```bash
install -m 400 -o root -g root /dev/stdin /var/lib/n8n/api-key
```

and read by the import unit as `$(cat /var/lib/n8n/api-key)`. It is the one credential in this
list created for the import path; when the sops migration lands, it moves there and the path
above disappears.

**The current key was created 2026-12-13 and expires 2027-01-11 23:00 UTC.** It is a stopgap:
replace it before expiry with a sops-managed key — an expired key is a silent outage of the
import path. It was updated the same day to hold **every `workflow:*` scope**, and the probe
(create, PUT ×2, publish, webhook, PUT on the published workflow, unpublish, delete) returned
200 at every step. The definitive key does not need all of them: the routine import uses
`workflow:list, workflow:read, workflow:update, workflow:activate`; `workflow:create` and
`workflow:delete` are only for the bootstrap and for probe cleanup, and `workflow:deactivate`
only if the unit must unpublish.
