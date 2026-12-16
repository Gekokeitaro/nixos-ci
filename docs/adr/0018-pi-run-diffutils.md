# ADR 0018 — Include diffutils in the run PATH

**Date**: 2026-12-16

## Context

After the guarded edit, `t06` redirects `diff -u` to `cart.diff`. The shell
creates an empty file even when it cannot find `diff` (#51).

## Decision

Add `diffutils` to `runPath` alongside the fixture tools in ADR 0009.

## Rationale

The harness inherits the launcher's explicit PATH. Installing `diff` for
the login user does not make it available to the harness. Check the installed
launcher with `bash tests/pi-run-path.sh` without starting a battery.
