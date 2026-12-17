# Radiance on the Radeon 680M

Manual text inference from a compatible upstream `.rad` container. Use a
small model supporting 32k context. Renaming a GGUF does not convert it.
See [inventory](../../INFRA.md) and [why this host is separate](../../docs/adr/0019-radiance-native-rdna2.md).

## Build and provision

From the repository root, run `python3 -m unittest discover -s tests -v`
with PyYAML installed. These checks inspect declarations. On a Linux Nix
builder, build the image and check the log for HIP and `libr2d`:

```bash
set -o pipefail
nixos-rebuild build-image --image-variant lxc --flake .#nixos-radiance -L 2>&1 | tee radiance-build.log
```

Import the resulting template into Proxmox as an **unprivileged** LXC.
Choose an unused CTID and configure networking before first access.
Allow nesting for systemd mount namespaces. Enable cgroup v2 memory control;
set the container limit at or below 16384 MiB with no swap.
Pass `/dev/kfd` and only the 680M's `/dev/dri/renderD*` through Proxmox
with read/write device permission and guest GIDs matching `video` and
`render` respectively. Check `getent group video render` inside the guest.
Bind the model directory at `/models` read-only (`ro=1`); make the file
readable by the guest service user. Do not mount the host's whole `/dev`.

Log in as `nixos-radiance` by key. Run `sudo nix-channel --update` and
clone this repository inside the guest for later changes. Later deploys run
from Forgejo: dispatch `deploy-radiance.yml` on `main` (it switches the host
over SSH as `nixos-radiance`); the first application of a new
`deployRunner` key is still manual, because a key cannot deploy itself.
From its root:

```bash
sudo nixos-rebuild switch --flake .#nixos-radiance
systemctl cat radiance
sudo -u radiance radiance --config hosts/nixos-radiance/radiance.yaml --check
```

`--check` validates configuration without opening weights. To check rejection,
run it against a temporary copy with an unknown top-level key: expect nonzero.
With `/models/local.rad` absent, `sudo systemctl start radiance` must leave
the unit inactive (condition skipped). It has no boot target or retry loop.

## Manual smoke test

Reserve the GPU first: no concurrent serving or benchmarks. Confirm the
native device name and model access, then start:

```bash
sudo -u radiance rocminfo | grep gfx1035
sudo -u radiance test -r /models/local.rad
findmnt -T /models -o TARGET,OPTIONS
sudo systemctl start radiance
sudo journalctl -u radiance -b --no-pager | tee radiance-start.log
systemctl show radiance -p MemoryMax -p MemorySwapMax -p MemoryCurrent
ss -ltn
curl -fsS http://127.0.0.1:8000/health
curl -fsS http://127.0.0.1:8000/v1/models
sudo systemctl stop radiance
```

Expect the RDNA2 plugin, an IPv4 loopback listener and the `local` entry.
Check the journal for load failures even if health succeeds. If the mount
namespace fails, check Proxmox nesting and read-only mount permissions.
Stop the unit on failure; roll back a bad switch with `sudo nixos-rebuild switch --rollback`.

## Fit limits

[The baseline](radiance.yaml) leaves 512 MiB of the 4 GiB carve-out outside
the GPU claim. Weights, BF16 KV for one sequence and scratch must fit together.
The host ledger is separate; optional pinned weight, prefix and checkpoint
pools are off. A 512-token prefill step bounds temporary work. No speculation.
These are starting limits, not measurements. Fleet accounting is not a hard
RSS cap, especially for a single model. The 16 GiB service ceiling applies
to cgroup-charged memory; device allocations may escape it. Verify the
effective cgroup limits and monitor `VmRSS` and `VmHWM` in `/proc/<pid>/status`
during load. Stop on excess or a device mismatch; use a smaller compatible
container if it cannot fit.
