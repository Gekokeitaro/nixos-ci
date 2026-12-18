# ADR 0005 — one deploy workflow for both llama-swap hosts, named by its caller

**Date**: 2026-11-27

**Status**: Accepted. Superseded by [ADR 0021](0021-retire-vulkan-backend.md).

## Context

ADR 0004 gave the Vulkan host its own dispatch-only workflow so a push could never
rebuild the comparison bench. That left three copies of the same deploy (ROCm,
Vulkan, and the gateway's, which shares nothing but the shape) and two files whose
only real differences are the host, the user and the trigger.

The trigger is where the two hosts genuinely differ, and Forgejo expresses it per
job: `jobs.<job_id>.if` can read `forgejo.event_name`, and `workflow_dispatch.inputs`
supports `type: choice`. So one file can hold "push always deploys ROCm, a dispatch
names its target" without a branch in a shell script.

Two constraints shaped the result:

- **The file name is an API contract.** `POST
  /repos/{owner}/{repo}/actions/workflows/{workflowfilename}/dispatches` is indexed
  by file name — the swagger of the instance (Forgejo 15.0.11) has no numeric id —
  and n8n already dispatches `deploy-llamaswap-rocm.yml` with a
  `{"ref":"main"}` body. Renaming the file breaks that caller; keeping the old name
  in a file that also deploys Vulkan leaves a permanent lie instead. The rename is
  taken once, deliberately, and n8n moves with it.
- **A deploy that lands mid-measurement destroys the run.** A push cannot be
  stopped, but a dispatch is a decision and can be refused. n8n's dispatch is
  automatic, so the refusal is what protects a battery from it.

## Decision

- `.forgejo/workflows/deploy-llamaswap.yml` replaces `deploy-llamaswap-rocm.yml` and
  `deploy-llamaswap-vulkan.yml`. One file, two jobs.
- `on.push` (`main`, `llamaswap-rocm`) deploys **ROCm only**. `workflow_dispatch`
  takes `target: choice [rocm, vulkan, both]`, default `rocm`, and all its values
  are strings — Forgejo's dispatch body carries string inputs only.
- `deploy_rocm` runs when `forgejo.event_name == 'push'` or `target` names it.
  `deploy_vulkan` needs it, runs only on a dispatch whose target is not `rocm`, and
  with `target: both` fails unless `needs.deploy_rocm.result` is `success`. The
  comparison is made in a step, from the `needs` context passed through `env`, not
  inside an `if` expression.
- Both jobs refuse to deploy while a measurement is alive on their target host
  (`bench_model.sh`, `spec-bench.sh`, `rss-ladder.sh`, `ctx-ceiling.sh`,
  `llama-bench`). On the ROCm job the guard is limited to dispatches: a push cannot
  be stopped, so pretending to guard it would only hide the rule.
- Workflow-level `concurrency` with `cancel-in-progress: false`: a queued deploy
  waits for the running one. Without the block, Forgejo cancels a running
  invocation when a push arrives, which would kill a Vulkan switch mid-flight.
- n8n dispatches `deploy-llamaswap.yml` with
  `{"ref":"main","inputs":{"target":"rocm"}}`. `target` is sent explicitly so the
  automation never depends on the form's default.
- The `update-llama-bench-runner` bump stays inside each job. Jobs have separate
  checkouts, so a `both` dispatch can resolve two consecutive runner revisions; each
  job log names the one it built with.

## Rationale

The strict order the measurement needs — ROCm first, Vulkan only after it, and only
if it landed — becomes a property of the workflow (`needs` plus a checked result)
instead of a rule somebody remembers while clicking. At the same time the automatic
path keeps exactly the behaviour it had: a push reaches ROCm and nothing else, and
`inputs.target` is empty on a push so the Vulkan condition cannot be satisfied by
accident.

The rename is the price of not leaving a file called `-rocm` that also deploys a
second host. A wrong file name is invisible; a 404 in n8n is not, and it is fixed in
one field of one node.

## Consequences

- **Pushing this change breaks n8n's dispatch until its node is updated**: the old
  URL 404s, so the next scheduled run fails loudly. The two edits belong together.
- A dispatch that lands during a measurement fails instead of deploying. Someone, or
  something, has to re-dispatch; that is the intended trade.
- The guard knows only the scripts it names. A new measurement script must be added
  to both jobs' `pgrep` list, or a dispatch will kill it.
- A push that arrives during a manual Vulkan deploy waits for it. The hourly mirror
  sync can therefore be delayed by a few minutes, never cancelled.
- `nixos-llamaswap-vulkan` still has no `configurationRevision`; its generation is
  identified by activation time and `/props`'s `build_info`.
