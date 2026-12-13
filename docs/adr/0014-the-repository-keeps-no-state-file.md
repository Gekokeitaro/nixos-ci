# ADR 0014 — the repository keeps no state file

**Date**: 2026-12-13

**Status**: Accepted. The three `MEMORY.md` files are deleted in the same change.

## Context

The 2026-11-10 decision, "one document per scope, memory split by repo", gave every repository a
`MEMORY.md` holding what was deployed. On this repo that became three files — the root one, plus
one per llama-swap host and one for `nixos-pi-agent` — and each of them accumulated what the
following sections of a deployment already hold better:

- **Deployed state** — generation ids, llama.cpp build numbers, pins, unit names — is derivable
  (`readlink -f /run/current-system`, `/props`, `git log`, the pin in `configuration.nix`) and is
  stale the moment the next deploy lands. A hand-written copy of it is wrong more often than it is
  right, and it is the first thing a reader trusts.
- **Served configuration** — each model's `--ctx-size`, spec flags, sampling — belongs to the
  model file that applies it, and is already commented there with the measurement behind it.
- **Measured numbers** belong in `llama-bench-runner/measurements/` or
  `ai-tests/measurements/`, where a run's log and date sit beside them.
- **Rules, constraints and traps** belong in `AGENTS.md`.
- **Open work** belongs in `TASKS.md`.
- **Addresses and ports** belong in `INFRA.md`.
- **Finished history** belongs to Git.

The files drifted exactly as the 2026-11-10 entry predicted a duplicate would, and every one of
their live facts had a real owner elsewhere.

## Decision

1. This repository keeps **no state file**. There is no `MEMORY.md` in the root, in a host
   directory, or anywhere else.
2. What is deployed is read from the host and from Git at the moment it is needed. Nothing in the
   repository restates it.
3. A fact that would have gone into a state file goes instead to its owner: `TASKS.md` (open work),
   `AGENTS.md` (rules and constraints), `INFRA.md` (addresses and ports), the model file (served
   configuration), a `measurements/` file (numbers), Git (history).
4. The open items the state files held are moved into `TASKS.md`, so a session that starts from
   `AGENTS.md` and `TASKS.md` still sees all the open work.

## Rationale

A fact with one owner can be wrong only in one place, and that place is checked by a test, a run
or a `readlink`. A copy has no test, so its only maintenance is a human remembering to update it
after the thing it describes has already changed — the failure mode that produced this file. The
cost of reading the truth from the host is one command; the cost of trusting a copy is a deploy
that quotes a generation nobody ran.

Supersedes the "state lives in a `MEMORY.md` per repo" clause of `DECISIONS.md`, 2026-11-10. The
rest of that entry — one document per scope, an immutable decision log — stands.
