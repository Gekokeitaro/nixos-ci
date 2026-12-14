# Credentials that live outside sops

Hand-managed secrets on the hosts. Paths only, never values. Each is `0400` and owned by the
user or root named below. The goal is to move every one of these into sops; the age keys are
the exception, because they are what unlocks sops.

| Secret | Host | Path | Owner | Consumed by | Migration |
|---|---|---|---|---|---|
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

## The benchapi token

`benchapi_token` lives in `hosts/llamaswap-lxc/secrets.yaml` (recipients `nixos-ci` and
`nixos-llamaswap-rocm`). The ROCm host is the only one that enables sops — `hosts/llamaswap-lxc/configuration.nix`
is shared with Vulkan, so the block is `mkIf isLlamacppRocm` — and its age key is derived from its
SSH host key (`sops.age.sshKeyPaths`), so a reinstalled host must be re-added as a recipient. The
`benchapi` unit reads `/run/secrets/benchapi_token`; the 0400 file at `/var/lib/benchapi/token` is
gone (removed 2026-12-14). Rotate with `sops set hosts/llamaswap-lxc/secrets.yaml
'["benchapi_token"]' '"<new>"'` and a switch.

## The pi-agent tokens

`coreapi-token` and `pi-land-token` moved out of this list on 2026-12-13: both live in
`hosts/nixos-pi-agent/secrets/pi-agent.yaml` (recipients `nixos-ci` and `nixos-pi-agent`).
`coreapi` loads `/run/secrets/coreapi-token` as the `coreapi-token` credential; `pi-land` keeps
`/var/lib/pi-land/token`, which is now the sops secret's own path (owner `pi-land`, `0400`), so its
`-token-file` default still points where it did. To rotate either:

```bash
sops set hosts/nixos-pi-agent/secrets/pi-agent.yaml '["coreapi-token"]' '"<new value>"'
```

then commit and switch. That file also holds `pi-api-key`; a `sops set` on one key rewrites the
whole file, so read it back before committing.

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
