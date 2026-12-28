# 0025 — Keep the latest ROCm switch and test closures on CI

2026-12-28

**Context.** CI builds the ROCm system and activates it over SSH. The target's
system profile protects only its own store. GC on CI removed llama-cpp, forcing
the next deploy to compile it again (#19).

**Decision.** After successful activation, use the store path printed by
`nixos-rebuild` as the input to `nix build --out-link` on CI. Keep one link per
action in the runner's state directory. A failed activation leaves both links
alone. A root failure fails the job after activation.

**Rationale.** Moving the build to the inference host with `--build-host`
would make compilation compete with inference for memory and CPU. Two stable
links bound retention and keep a branch test from evicting production. Each
link retains the whole runtime closure, including llama-cpp, across checkout
cleanup and GC. Changing the llama-cpp derivation can still require a rebuild.
