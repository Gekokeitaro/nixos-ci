# AGENTS.md — nixos-ci

Context guide for LLM agents working on the `nixos-ci` host.

## Purpose

Development machine for building and updating LXC images. It also runs one
Forgejo runner instance:

- `ci` — label `host:host`; executes the deployment workflow with
  `nixos-rebuild` and SSH.

## Services & ports

| Service | Port | Notes |
|---|---|---|
| `forgejo-runner-ci` | — | Host runner; `PATH` includes `nix`, `nixos-rebuild` and `openssh`; loads the `deploykey` credential |

No inbound TCP ports. The runner connects outbound to `nixos-forgejo`.
Addresses and ports are in [INFRA.md](../../INFRA.md).

## Dependencies

- `nixos-forgejo` for runner registration and Actions.
- SSH alias `nixos-llamaswap-rocm` points to the ROCm host (see
  [INFRA.md](../../INFRA.md)), used by the deployment workflow.
- The `deploy-runner` public key is authorized in
  `hosts/llamaswap-lxc/configuration.nix`.

## Secrets

sops-nix with `defaultSopsFile = ./secrets.yaml` and
`age.keyFile = "/home/nixos-ci/.config/sops/age/keys.txt"`:

- `forgejo-runner-token` — used by the `ci` runner.
- `deploy-key` — mode `0400`; exposed to `forgejo-runner-ci` as the
  `deploykey` systemd credential.

## Special config

- Runner `ci`: UUID `15ab8222-2f49-49a6-8969-828b64614dc3`, labels
  `["host:host"]`, service `forgejo-runner-ci`.
- `programs.ssh.extraConfig` maps `nixos-llamaswap-rocm` to the ROCm host
  address (see [INFRA.md](../../INFRA.md)).
- User `nixos-ci` has wheel access. For `deployRunner` bootstrap and the manual
  reboot after `deploy-ci.yml`, see [the runbook](../../README.md#manual-actions-and-first-access).

## Deployment workflow

`.forgejo/workflows/deploy-llamaswap.yml` runs on the `ci` runner
(`runs-on: host`):

- Triggers: push to `main`, push to `llamaswap-rocm`, and manual dispatch.
- `main` → `nixos-rebuild switch --flake .#nixos-llamaswap-rocm`.
- `llamaswap-rocm` → `nixos-rebuild test` (activates in the running system
  without making it the boot default; a reboot reverts it).
- The deploy key is read from
  `/run/credentials/forgejo-runner-ci.service/deploykey` and passed to Nix
  through `NIX_SSHOPTS`.

## Constraints

- A push to `main` deploys `nixos-llamaswap-rocm` to production. Do not push
  work-in-progress configuration to `main`.
- If `nixos-forgejo` moves, update the runner connection URL in
  `hosts/nixos-ci/modules/forgejo-runner.nix`.
- If the llama-swap host moves, update `programs.ssh.extraConfig` and the
  `HostName`; the workflow targets the alias, not an IP.
- The `ci` service fails without the `deploy-key` secret. Rotate it in sops,
  not in the workflow.
- Only `nixos-llamaswap-rocm` is automated. Other hosts are applied manually.

## Modification guide

### Rotate a runner token

1. Regenerate the token in the Forgejo UI.
2. Update `hosts/nixos-ci/secrets.yaml` with `sops edit`.
3. Re-apply `nixos-ci` (`nixos-rebuild switch --flake .#nixos-ci`).

### Rotate the deployment key

1. Generate a new key pair and authorize the public key in
   `hosts/llamaswap-lxc/configuration.nix` (and apply that host).
2. Put the private key in `hosts/nixos-ci/secrets.yaml` under `deploy-key`.
3. Re-apply `nixos-ci` so systemd refreshes the credential.

### Add a runner or label

Add a new `services.forgejo-runner.instances.<name>` entry, set its connection
UUID and token, and choose labels that match the workflows. Keep the `ci`
instance reserved for jobs that need the host and the deploy credential.

## Skills

Load the `caveman` skill at the start of every session (`skill` tool, id `caveman`).
