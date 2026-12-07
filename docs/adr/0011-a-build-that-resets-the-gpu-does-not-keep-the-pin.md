# ADR 0011 — a build that resets the GPU does not keep the pin

**Date**: 2026-12-07

**Status**: Accepted. The pin change is deployed (`2ad7310`), `/props` on
`nixos-llamaswap-rocm` reads `b12774-1715275`, and the user approved the rollback before the
push.

## Context

On 2026-12-07 the ROCm host moved from `v1.1.0` (`1715275`, `b12774`) to `v1.1.1` (`1579b02`,
`b12977`). Every spec verification of the Bonsai 9B that day failed inside 30–45 minutes of
load: four `Memory access fault … Page not present or supervisor privilege` arms, or a KFD
ring hang at 100 % GPU busy, each ending in a Proxmox `dmesg` `MODE2` GPU reset
(`Queue preemption failed` → `device wedged, but recovered through reset`). After each reset
`tg64` read **4.31** against a 25.2 baseline, and only a power-off, unplugged, cleared it.
Container memory was never the trigger (peak 12.5 of 18 GiB, no swap, no OOM), and the device
was not hot (45 °C).

The same grid on `v1.1.0`, rebuilt with the current nixpkgs, completed **45 of 45 arms** in
88 minutes with guards 24.99–25.44 and no reset (`llama-bench-runner`,
`measurements/ternary-bonsai-2-9b-q2_0/verify-2026-12-07.md`). The build is the only variable
that changed.

## Decision

1. `packages/llama-cpp/versions.nix` pins **v1.1.0** again (`1715275`, `b12774`).
2. A later llama.cpp release earns the pin with the same A/B before it is served: a full spec
   grid on one GGUF, guards watched, and no `amdgpu` reset in `dmesg`. A release that resets
   the device is rolled back and recorded here, not debugged on the serving host.
3. `nix run .#update-llama-cpp` is still the only writer of the file, so a bump is a deliberate
   A/B, not a routine update.

## Rationale

The host is a GEEKOM A6 with a Radeon 680M (`gfx1035`) whose 4 GiB carve-out pushes every model
through the GTT, so a GPU reset costs the whole serving host until someone unplugs it — the
`tg64 4.31` state is not recoverable from software. A build that can trigger that under normal
load is not shippable, whatever its changelog says, and the grid that clears it is the same
instrument that caught it. Keeping the rollback one file deep also keeps the cost of being wrong
low: the previous store path is on the host, so going back is a switch, not a rebuild.
