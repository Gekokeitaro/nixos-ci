# ADR 0020 — Snapshot each task wiki under the run lock and restrict factory sudo

**Date**: 2026-12-17

## Context

The next phase clears `work/` as soon as it acquires the run lock. The door publishes
the previous phase's wiki after polling coreapi, so reading `work/wiki.md` then can
publish another run's text. The dedicated SSH login introduced in #82 still allowed
a shell as the account that owns the Forgejo token.

## Decision

For `plan`, `implement`, `review`, `integrate` and `supervise`, `pi-runner` validates
the handoff and wiki and renames a temporary copy into `artifacts/<run_id>/wiki.md`
before releasing the lock. A reused run directory or failed copy fails the run.
Directories use 0750 and the file 0640. `pi-land` reads through its membership in
`pi-runner`. The door publishes that run's copy before recording success.
`curate` maintains durable pages separately.

The factory logs in as `n8n`. Sudo permits only `pi-land prep *` as root and the
`pi-land` binary as its own user. Inspection, notifications and label changes use
CLI verbs. The separate administrative login retains its own keys.

## Rationale

The run id binds publication to the phase that produced the document even if
another phase has started. Group read access lets the publisher use that copy
without granting the SSH login direct file access. The CLI must validate its
arguments, especially those accepted by privileged `prep`. Switch the CLI and
workflows together; see [Bringing it up](../../n8n/coreapi/README.md#bringing-it-up).
