# 0019 — Isolate upstream Radiance on native RDNA2

Date: 2026-12-16

**Context:** The Radeon 680M is shared with the inference and benchmark hosts.
The existing ROCm compatibility override changes the device identity. Upstream
Radiance selects its RDNA2 kernel plugin by architecture.

**Decision:** Build pinned Codeberg sources with the locked nixpkgs HIP toolchain
for gfx1035. Give Radiance its own unprivileged LXC, manual loopback service
and read-only local model. Use no architecture override or gateway registration.

**Rationale:** Native selection makes missing kernels visible. A separate unit
lets the operator schedule exclusive GPU use without replacing the serving
stack. It does not partition the physical GPU or guarantee model fit.
