# 0016 — Dispatch the gateway and stage the Actions hosts

2026-12-15

**Context:** The shared flake changes both clients and the gateway. A mirror
push could remove the leased address before either client moves. Forgejo
records the result of a job running on CI; restarting either can lose it.

**Decision:** Supersede ADR 0004's push exception for OmniRoute. Dispatch
Hindsight and pi-agent before the gateway. Keep ROCm's push paths. Dispatch
Forgejo and CI separately using `boot` over SSH, including CI itself. Confirm
the expected profile and executable LXC init before reporting staging success.
Reboot and [verify activation](../../README.md#manual-actions-and-first-access)
one host at a time after the job finishes.

**Rationale:** A human controls the client migration and outage window.
The existing deploy credential reaches wheel accounts without running the
runner as root. The key now grants administrative access to CI itself and
Hindsight, so only trusted revisions may run on this runner.
