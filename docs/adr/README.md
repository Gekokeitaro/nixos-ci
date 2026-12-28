# ADRs — the nixos-ci decision log

Decisions taken after `DECISIONS.md` froze at its 300-line ceiling (2026-11-15),
one file per entry, numbered in the order they were taken. The format is date,
context, decision, rationale; an accepted decision is never rewritten — a later
one supersedes it. Cross-repo decisions live in the workspace's own
`docs/adr/`; this directory holds the ones that belong to this repository.

| ADR | date | title |
| --- | --- | --- |
| [0001](0001-the-missing-nix-binary-is-the-constraint.md) | 2026-11-15 | the missing `nix` binary is the constraint, not the operating system |
| [0002](0002-role-profiles-share-one-entry-and-one-geometry.md) | 2026-11-18 | role profiles share one entry and one sampler geometry |
| [0003](0003-llama-cpp-pins-live-in-one-file.md) | 2026-11-27 | llama.cpp pins live in one file, and its build metadata is derived |
| [0004](0004-vulkan-deploys-on-dispatch-only.md) | 2026-11-27 | the Vulkan host deploys on dispatch only, and never over a running measurement |
| [0005](0005-one-deploy-workflow-for-both-hosts.md) | 2026-11-27 | one deploy workflow for both llama-swap hosts, named by its caller |
| [0006](0006-vulkan-is-a-bench-never-a-serving-fallback.md) | 2026-11-29 | the Vulkan profile is a bench, never a serving fallback |
| [0007](0007-remove-unused-docker-runner.md) | 2026-11-30 | remove the unused Docker runner |
| [0008](0008-the-task-stage-builds-its-own-systemd-run.md) | 2026-12-06 | the `task` stage builds its own `systemd-run` |
| [0009](0009-the-ai-tests-harness-is-a-store-package.md) | 2026-12-08 | the ai-tests harness is a store package with its dependencies |
| [0010](0010-shared-host-boilerplate-lives-in-plain-common-files.md) | 2026-12-07 | shared host boilerplate lives in plain common files |
| [0011](0011-a-build-that-resets-the-gpu-does-not-keep-the-pin.md) | 2026-12-07 | a build that resets the GPU does not keep the pin |
| [0012](0012-the-run-fence-is-netfilter-on-the-uid.md) | 2026-12-09 | the run fence is netfilter keyed on the uid, not a slice property |
| [0013](0013-the-factory-runs-as-its-own-uid.md) | 2026-12-11 | the factory runs as a second uid, fenced apart from the battery |
| [0014](0014-the-repository-keeps-no-state-file.md) | 2026-12-13 | the repository keeps no state file |
| [0015](0015-pve-static-ipv4.md) | 2026-12-15 | Proxmox owns static IPv4 on verified LXCs |
| [0016](0016-manual-cutover.md) | 2026-12-15 | dispatch the gateway and stage the Actions hosts |
| [0017](0017-private-database-pilot.md) | 2026-12-16 | move only n8n database traffic to a second interface |
| [0018](0018-pi-run-diffutils.md) | 2026-12-16 | include diffutils in the run PATH |
| [0019](0019-radiance-native-rdna2.md) | 2026-12-16 | isolate upstream Radiance on native RDNA2 |
| [0020](0020-factory-wiki-and-permissions.md) | 2026-12-17 | snapshot each task wiki under the run lock and restrict factory sudo |
| [0021](0021-retire-vulkan-backend.md) | 2026-12-18 | retire the Vulkan llama-swap host and backend |
| [0022](0022-therock-gfx1035-sdk.md) | 2026-12-20 | package a pinned TheRock gfx1035 SDK as an optional alternate |
| [0023](0023-write-guard-containment-for-caged-runs.md) | 2026-12-27 | contain the write/edit tools inside the cage's writable dirs |
| [0024](0024-radiance-temporary-mirror.md) | 2026-12-28 | fetch Radiance from the temporary read-only mirror |
| [0025](0025-rocm-ci-gc-roots.md) | 2026-12-28 | keep the latest ROCm switch and test closures on CI |
