# ADR 0004 — the Vulkan host deploys on dispatch only, and never over a running measurement

**Date**: 2026-11-27

**Status**: Superseded by [ADR 0005](0005-one-deploy-workflow-for-both-hosts.md).

## Context

`nixos-llamaswap-vulkan` shares `hosts/llamaswap-lxc/configuration.nix` with the
ROCm host and was applied by hand. That was fine while it was inactive. From
2026-11-27 it runs the same pinned llama.cpp (`b12774-1715275`, v1.1.0) and is
used to measure the Vulkan backend against ROCm on the same GGUF, so it has to be
able to follow a change that was already applied to ROCm — otherwise the two
tables come from different code.

Two of the existing rules pull in opposite directions here:

- A push to `main` deploys `nixos-llamaswap-rocm` and restarts its llama-swap.
  Extending that trigger to Vulkan would rebuild a second box on every commit,
  including the hourly GitHub mirror sync, for a machine that is only needed when
  a comparison is being prepared.
- A switch restarts llama-swap and kills whatever is measuring. The ROCm workflow
  cannot avoid this — it is automatic — so the workspace rule is "never push while
  a measurement runs". A manual workflow can do better than a rule: it can refuse.

The deploy key already exists (`deploy-key` in sops, exposed to
`forgejo-runner-ci`) and is authorized in `hosts/llamaswap-lxc/configuration.nix`,
which both hosts share. The Vulkan host has now been applied by hand with that
file, so the key is authorized there and the bootstrap is done.

## Decision

- `.forgejo/workflows/deploy-llamaswap-vulkan.yml` runs on `workflow_dispatch`
  only. No `push` and no `schedule`: the Vulkan host is brought up to date on
  demand, never as a side effect of a commit.
- It refuses to deploy while a measurement is alive on the host, checked with
  `pgrep` for `bench_model.sh`, `spec-bench.sh`, `rss-ladder.sh`,
  `ctx-ceiling.sh` and `llama-bench`. A refusal costs a dispatch; a deploy over a
  battery costs the battery.
- It runs `nix run .#update-llama-bench-runner` before building, like the ROCm
  workflow, so a dispatched Vulkan deploy never serves older benchmark scripts
  than ROCm does. The bump stays uncommitted and the job log is its record.
- It checks the deploy key over SSH first and names the bootstrap explicitly when
  the key is not authorized yet, instead of leaving a bare `Permission denied`.
- The rest of the host set is unchanged: only ROCm and OmniRoute deploy on a push.

## Rationale

The trigger is the policy: an automatic Vulkan deploy would cost a rebuild per
commit and put a second production-shaped restart into every push, while the
machine is only needed when a comparison is on. Dispatch keeps that decision in
the hands of whoever is about to measure, and the `pgrep` gate turns the
"never while measuring" rule into something the workflow enforces instead of
something a person has to remember.

## Consequences

- A change applied to ROCm is **not** applied to Vulkan until someone dispatches
  the workflow. A comparison that skips the dispatch measures two different
  generations, so the first step of one is to dispatch it and read the
  `build_info` of both hosts.
- The `pgrep` gate only knows the scripts it names. A new measurement script must
  be added to that list, or a dispatch will kill it.
- `nixos-llamaswap-vulkan` still has no `configurationRevision`, so the generation
  is identified by its activation time and by `/props`'s `build_info`, not by a
  commit.
