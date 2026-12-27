# ADR 0023 — Contain the write/edit tools inside the cage's writable dirs

**Date**: 2026-12-27

**Status**: Accepted.

## Context

Issue #108 gathered the harness-side hardening candidates for `nixos-pi-agent`
and asked which to apply. The candidates were verified against pi v1.7.0, the
version nixpkgs pins and the host runs:

- the `tool_call` event can block a call: the handler returns
  `{ block: true, reason?, terminate? }`; `event.input` is mutable and is not
  re-validated after the handler, so a refusal must name the refused path
  itself;
- pi's own security docs state that extensions and trust settings create no
  security boundary — the cage (`bwrap` and its `SANDBOX_*` binds, above the
  netfilter fence) is the boundary, and an extension is defence in depth only;
- a `spawnHook` for `bash` sees an opaque command string; `--tools` /
  `--exclude-tools`, `--approve` / `trust.json` and `--system-prompt` do not
  constrain what a tool call targets.

## Decision

- Apply a `tool_call` guard for the `write`/`edit` tools, shipped through
  `piRunner.extensions` only (`packages/pi-write-guard`): the target is
  canonicalised against the session cwd and refused when it is not strictly
  under a root, and a symlink that resolves outside the roots is refused too.
  The roots are the `SANDBOX_WORK`, `SANDBOX_SESSIONS`, `SANDBOX_TMP` and
  `SANDBOX_HANDOFF` env vars, read at call time — they are the cage's own
  writable dirs, so the guard cannot diverge from the cage's configuration.
  With no root set (the login user's session, any non-caged context) the
  extension is inert; on any internal error it fails open, because the cage is
  the boundary and an extension bug must never break a battery. A refusal
  reaches the model as a legible tool-result block — no `terminate`, the model
  retries with a legal path — and reaches the console as a `pi-write-guard:`
  line.
- Skip the `bash` `spawnHook`. The issue's own criterion — worth it only where
  no cage exists — excludes it: every baseline run is caged (`GUARD=1`;
  `GUARD=0` folders are debug artefacts, never a baseline), and an opaque
  command string defeats rule-based guards.
- Record `--tools`/`--exclude-tools`, `--approve`/`trust.json` and
  `--system-prompt` as not levers.

## Rationale

The guard refuses earlier and legibly: the model sees which path was refused
and which dirs are writable, instead of a write failing inside `bwrap` with an
errno. Defence in depth that cannot diverge from the cage: the allow roots are
the cage's own env vars, read per call. Zero effect outside caged runs: a
non-caged context carries no `SANDBOX_*`, so the extension is inert and
silent there. And the `GUARD=0` debug path gains containment for free, because
`run.sh` exports `SANDBOX_*` regardless of the guard.