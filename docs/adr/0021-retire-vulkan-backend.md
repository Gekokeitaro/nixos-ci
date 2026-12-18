# ADR 0021 — Retire the Vulkan llama-swap host and backend

**Date**: 2026-12-18

**Status**: Accepted. Supersedes [ADR 0005](0005-one-deploy-workflow-for-both-hosts.md)
and [ADR 0006](0006-vulkan-is-a-bench-never-a-serving-fallback.md); ADR 0004 was
already superseded by ADR 0005.

## Context

Vulkan was deprecated in favour of ROCm. `nixos-llamaswap-vulkan` never served
models: ADR 0006 kept it only as a comparison bench after three batteries ended
in a wedged device and a serving outage on the shared GPU. Its only address,
`192.168.18.12`, has been reassigned to `nixos-radiance` (CT 112), which now owns
that slot in `INFRA.md` and the Proxmox static IPv4 configuration.

Keeping the retired path costs more than deleting it: a second flake output, a
second `deploy_vulkan` job with `vulkan`/`both` dispatch choices, a
`isLlamacppRocm` conditional running through sops, drivers, packages and the
llama.cpp override, and documentation describing a host whose address now belongs
to another container.

## Decision

Remove the Vulkan llama-swap host and backend entirely:

- Remove `nixos-llamaswap-vulkan` from `flake.nix` and the `isLlamacppRocm`
  argument from the host configuration, `modules/gpu.nix`, `modules/benchapi.nix`,
  `packages/llama-cpp/default.nix` and `utils/update-llama-cpp.nix`.
- Make the ROCm configuration unconditional: the llama.cpp override uses
  `rocmSupport = true` and `vulkanSupport = false` with the HIP architecture flags
  always present; the sops block, `benchapi` service and firewall rule are always
  enabled; drop `vulkan-tools`, `AMD_VULKAN_ICD`, `GGML_VK_MAX_NODES_PER_SUBMIT`,
  `vulkan-loader` and the `nixos-llamaswap-vulkan` trusted user.
- In `.forgejo/workflows/deploy-llamaswap.yml`, delete the `deploy_vulkan` job and
  the `vulkan`/`both` choices. Keep the workflow filename and the `target: rocm`
  input because n8n dispatches `{"ref":"main","inputs":{"target":"rocm"}}` by file
  name; ROCm still deploys on push and a dispatch still refuses while a
  measurement is running.
- Delete the `nixos-llamaswap-vulkan` row from `INFRA.md`, update the host
  documentation and remove the Vulkan packaging cleanup from `TASKS.md`.

## Rationale

There is only one serving backend on this hardware. ADR 0006 established that
Vulkan is not a fallback or a serving profile; once Vulkan itself is deprecated,
the remaining bench-only path has no user, no host slot and no deploy target.
Deleting it removes dead conditionals from every configuration file and leaves a
single ROCm host with one deploy path.

## Consequences

- `nixos-llamaswap-rocm` is the only llama-swap flake output; the deployed package
  is unchanged because the ROCm host already resolved `rocmSupport = true` and
  `vulkanSupport = false`.
- Models that only ran through Vulkan remain not servable on this hardware, per
  ADR 0006.
- The Proxmox-side Vulkan LXC, if it still exists, is outside this repository and
  is removed by the operator; `.12` belongs to `nixos-radiance`.
- Historical traces stay in ADR 0004–0006 and the benchmark measurements.
