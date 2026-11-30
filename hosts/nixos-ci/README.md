# nixos-ci

Development machine for building and updating LXC images. It also runs one
Forgejo runner:

| Runner | Label | Purpose |
|---|---|---|
| `ci` | `host:host` | Deployment jobs with `nixos-rebuild` and SSH |

## Build

```bash
nixos-rebuild build-image --image-variant lxc --flake .#nixos-ci
```

## Exposed ports

No TCP ports opened. The runner connects outbound to `nixos-forgejo`
(addresses and ports in [INFRA.md](../../INFRA.md)).

## First boot

1. Import the tarball as LXC template in Proxmox and create the container.
2. Confirm the runner is active:

   ```bash
   systemctl status forgejo-runner-ci.service
   ```

3. Check the Forgejo dashboard (see [INFRA.md](../../INFRA.md) for its address)
   — `ci` should appear under **Actions → Runners**.

## Automatic deployment

The workflow `.forgejo/workflows/deploy-llamaswap.yml` runs on the `ci`
runner:

- push to `main` → `nixos-rebuild switch` against `nixos-llamaswap-rocm`;
- push to `llamaswap-rocm` → `nixos-rebuild test` (activates the new
  configuration in the running system without making it the boot default, so a
  reboot reverts it).

The target is the SSH alias `nixos-llamaswap-rocm` → its address is in
[INFRA.md](../../INFRA.md). The
deploy key is the sops secret `deploy-key`, loaded by systemd as a credential.

> [!WARNING]
> Pushing to `main` deploys the ROCm host. Do not push unfinished configuration.

## Secrets

Managed with sops-nix in `./secrets.yaml`:

- `forgejo-runner-token` — used by the `ci` runner.
- `deploy-key` — private key used by the deployment workflow.

Rotate a token:

1. Regenerate it in the Forgejo UI.
2. Update `hosts/nixos-ci/secrets.yaml` with `sops edit`.
3. Re-apply: `nixos-rebuild switch --flake .#nixos-ci`.

## SSH

```bash
ssh nixos-ci@<IP>
```

## Apply changes

Remote:

```bash
nixos-rebuild switch --flake .#nixos-ci --target-host <user>@<ip> --elevate=sudo
```

Inside the container:

```bash
sudo nixos-rebuild switch --flake .#nixos-ci
```
