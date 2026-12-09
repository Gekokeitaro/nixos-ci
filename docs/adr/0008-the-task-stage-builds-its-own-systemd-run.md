# ADR 0008 — the `task` stage builds its own `systemd-run`

**Date**: 2026-12-06

**Status**: **Superseded on 2026-12-08** by the workspace decision "the factory's executor is a
`task` stage over `pi-run`" (`../../../DECISIONS.md`): no `piapi` is written, `coreapi` grows the
`task` stage and execs `pi-run`, and the option below is kept unamended as the record of the split
that was not taken.

## Context

Session 10 designed `pi-run` as the one thing `piapi` executes, and Phase C adds a second stage
beside `battery`: `task`, one factory phase over a real clone. They are not the same call.

- `pi-run` requires `--model`, refuses without it, and runs `bash battery/run.sh`, whose output is
  rows. Its record is `meta/<stamp>/`, keyed by the instant it started, and it writes no run id —
  that field exists only once the harness pin can be told where to write (`nixos-ci/TASKS.md`).
- A factory phase is `pi --print --session-dir <dir> -nc --model <client id> <prompt>` over the
  clone, whose output is `handoff/<phase>.md`. It needs an id that exists **before** the process
  starts, because `POST /runs` answers 202 and the caller polls `GET /runs/{id}` immediately.
- What both need from the host is not the binary, it is the slice: `IPAddressDeny=any` with one
  allowed address, which is a property of where a process starts, not of who starts it
  (`hosts/nixos-pi-agent/AGENTS.md`).

## Decision

1. `pi-run` stays the battery's way in and gains no second mode.
2. `piapi` starts a `task` itself: it mints the run id, creates `/var/lib/pi-agent/runs/<id>/`, and
   runs
   `systemd-run --slice=pi-runner --uid=pi-runner --pipe --wait --collect --unit=pi-task-<id> -- …`,
   writing its state to `runs/<id>/run.json` beside the log it serves.
3. `piapi` is a root service, so it repeats what `pi-run` does for a battery, on every start:
   `--slice=pi-runner --uid=pi-runner`, a `PATH` and `HOME` exported into the unit (a unit gets
   systemd's `defaultPath`, where `pi` is not), the run user's `~/.pi/agent` overlay, and fd 9 on
   `/run/pi-agent/run.lock` before anything is created.
4. Its 409 is that lock: a battery and a task never run together, because both compete for the one
   gateway and the one host.

## Rationale

**The fence is the slice, so a second launcher fences nothing new.** `pi-run` is not a security
boundary that `piapi` would be bypassing by calling `systemd-run` directly; the boundary is
`Slice=pi-runner`, and any unit started with those two flags lands on the same side of it. The risk
is not the second launcher but forgetting the flags in it, which is what point 3 makes assertable:
`piapi` builds argv in Go, so a fixture can fail when `--slice` is missing, and `pi-run` cannot be
tested that way here — its only test on this dev host is `bash -n`.

**The id has to exist before the process.** A battery can be keyed by its start instant because
nothing asks for it by name; a task is polled from the first second, and `piapi` owns
`GET /runs/{id}`. Handing that id down to a wrapper that writes its own record would mean two
writers for one run.

**`--guard` means nothing for a phase.** The battery's cage exists so a test can only write inside
its `work/`; a factory phase is *meant* to write its clone, its `handoff/` and its session, and its
isolation is the mount set the plan gives it at gate G0. A single wrapper would carry a flag with two
meanings, which is the same trap as `--timeout` was.

## Consequences

- `pi-run`'s 90-day `meta/` age does not cover `runs/<id>/`; `piapi` prunes its own, 30 days and 200
  runs (`ai-tests/TASKS.md`, task 7).
- Two records, one shape: `run.json` reuses the names a reader already knows from `meta.json`
  (`state`, `unit`, `cgroup`, `started_at`, `ended_at`, `exit_code`), so one script can read both.
- `GET /runs/{id}/log` serves a file, not the journal: `journalctl` on a unit needs a group that
  `piapi` should not be in, and the contract `benchapi` already uses is text with an offset.
- Phase C's gate gains two lines: a `task` ends with its handoff, and a `task` started while a
  battery runs is refused with the 409 that names it.
- `pi-run` is untouched by this: no flag, no record field, no unit name changes.

**Rejected**:

- **`pi-run task …`**, one file with two programs. It would put the run id into the battery path,
  where nothing needs it and where it was deliberately deferred, and it would make `--model`
  mandatory for something that must carry a prompt and a session instead.
- **A separate `pi-task` binary.** It is `pi-run` minus the battery pre-checks — a third copy of the
  launcher discipline, in shell, with no test beyond syntax.
- **`pi-land` running phases from inside the cage.** It holds the scoped token; the cage is the uid
  rule's whole point.

## Open

- The unit prefix: `pi-task-<id>` keeps `systemctl list-units 'pi*'` a whole view of the host's work;
  `piapi-<id>` says which service started it.
- One writer for `run.json` or two: a single writer in `piapi` is simpler, but a task killed by the
  host's backstop then leaves a record that is only as fresh as its last poll.
