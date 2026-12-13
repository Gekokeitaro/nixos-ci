# Credentials that live outside sops

Hand-managed secrets on the hosts. Paths only, never values. Each is `0400` and owned by the
user or root named below. The goal is to move every one of these into sops; the age keys are
the exception, because they are what unlocks sops.

| Secret | Host | Path | Owner | Consumed by | Migration |
|---|---|---|---|---|---|
| `coreapi` bearer | `nixos-pi-agent` | `/var/lib/coreapi/token` | root | `coreapi` unit, `LoadCredential` | sops |
| `pi-land` Forgejo token | `nixos-pi-agent` | `/var/lib/pi-land/token` | `pi-land` | `pi-land` CLI (push, PR, wiki) | sops |
| `benchapi` bearer | `nixos-llamaswap-rocm` | `/var/lib/benchapi/token` | root | `benchapi` unit, `LoadCredential` | sops |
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

Created once in the n8n UI (*Settings → n8n API*) and stored as the sops secret
`n8n_api_key` in `hosts/nixos-n8n/secrets.yaml`; sops-nix writes it to
`/run/secrets/n8n_api_key` with mode `0400`, root only. The `n8n-import` unit reads that path and
nothing else. To change it: create the new key in the UI, then

```bash
sops set hosts/nixos-n8n/secrets.yaml '["n8n_api_key"]' '"<new key>"'
```

commit, and let the host switch. There is no hand-written copy anywhere, so nothing goes stale.

Scopes: the routine import of the five published workflows needs
`workflow:list, workflow:read, workflow:update, workflow:activate`; `workflow:create` and
`workflow:delete` are only for a bootstrap or probe cleanup, and `workflow:deactivate` only if
the unit must unpublish.

**The key expires 2027-01-11 23:00 UTC** — its JWT carries the date. Recreate it before then: an
expired key fails `n8n-import` at the next boot or switch, loudly, and the workflows stop being
updated (the ones already live keep running). It was created 2026-12-13 with **every `workflow:*`
scope**, and a probe exercised create, PUT ×2, publish, webhook, PUT on the published workflow,
unpublish and delete: 200 at every step (`n8n/IMPORT.md`).
