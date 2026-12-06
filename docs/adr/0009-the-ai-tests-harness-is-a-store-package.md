# ADR 0009 — the ai-tests harness is a store package with its dependencies

**Date**: 2026-12-08

**Status**: Proposed.

## Context

`nixos-pi-agent` seeds `/var/lib/pi-agent/harness` at boot from a pinned `fetchgit`
checkout of `ai-tests`. Two things were missing from that picture: the harness's
npm dependencies (`jsdom`, `@earendil-works/pi-ai`, resolved through `NODE_PATH` at
the repo root) are not in Git and were never installed, and `pi-cage` — the name
`GUIDE.md` and `GLOSSARY.md` promised for the `bwrap` cage — did not exist as a
command, only as `battery/bin/pi-guard` inside `run.sh`'s `GUARD=1`.

## Decision

1. `hosts/nixos-pi-agent/packages/ai-tests-harness` packages the pinned checkout as
   a store path: `battery/` plus a `node_modules/` built by `pnpm_10` through
   `fetchPnpmDeps`/`pnpmConfigHook` (a fixed-output derivation, hashed like the
   `fetchgit` pin), `REVISION` written at build time, `battery/bin/pi-guard` made
   executable, and `battery/runs` symlinked to `/var/lib/pi-agent/runs` so the
   packaged tree itself can take a run.
2. `pi-seed` keeps seeding a writable copy — `run.sh` writes beside itself — but now
   copies `node_modules/` beside `battery/`, and gains `path = [ pkgs.util-linux ]`
   so its `flock` resolves (the live `pi-seed.service` failure).
3. `pi-cage` is a `writeShellScriptBin` in `modules/pi-runner`: it defaults
   `SANDBOX_WORK`/`SANDBOX_SESSIONS`/`SANDBOX_TMP` under `/var/lib/pi-agent/cage`
   and execs the pinned harness's `battery/bin/pi-guard`, so the mount set keeps one
   owner and no `bwrap`-inside-`bwrap` is introduced.
4. `git` joins the run `PATH` (`t29` builds a fixture repository); `runPath` is the
   only place a run's tools are named.
5. `nix run .#update-ai-tests` bumps the pin, mirroring `update-llama-bench-runner`:
   it rewrites `aiTestsRev` and the `hash` inside the `aiTests` fetchgit block.

## Rationale

**The store, not a checkout.** A run's `meta.json` quotes a revision; a branch or a
hand-copied tree cannot back that quote. `fetchgit` plus `fetchPnpmDeps` makes the
whole harness — scripts *and* the jsdom/pi-ai versions `pnpm-lock.yaml` pins — one
reproducible store path, and `REVISION`/`runs` inside it mean the packaged tree
answers `--select-only` and takes a `t07` with no checkout on the host.

**Seed still copies.** `run.sh` writes `runs/` beside itself and `battery/` must stay
writable for that; the seed's flock guard against swapping the tree mid-run stays
meaningful, so the copy stays — now of the complete package rather than the bare
checkout.

**`pi-cage` delegates, it does not re-implement.** `pi-guard` already owns the mount
set; `pi-cage` only supplies the writable dirs and the environment, which is also
what gate B1's `sudo -u pi-runner pi-cage pi --version` probe needs.

## Consequences

- Two hashes are uncomputed until a machine with `nix` builds them: the `fetchgit`
  SRI (`aiTests.hash`, currently `pkgs.lib.fakeHash`) and `pnpmDeps.hash` inside
  `ai-tests-harness` (also `fakeHash`). The pinned rev `a6b8135…` is local `main`
  HEAD of `ai-tests` and **must be pushed to GitLab before `fetchgit` can fetch
  it** — until then the host cannot switch.
- `pnpm_10`/`fetcherVersion = 3` was chosen as the proven in-tree pair; if the lock
  format or fetcher rejects it, the build error names the fix.
