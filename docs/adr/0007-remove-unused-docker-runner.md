# ADR 0007 — remove the unused Docker runner

**Date**: 2026-11-30

**Status**: Accepted.

## Context

`nixos-ci` had two Forgejo runners: `ci` (`host:host`) for deployment and
`nixos-runner` (`docker`) for containerized jobs. The Docker runner was
unregistered, and its failing service caused activation of the host
configuration to end with `status 4`. The `host:host` runner successfully
handled the n8n-triggered deployment. No current workflow uses the `docker`
label.

## Decision

Remove the `nixos-runner` instance and its Podman dependency from the desired
`nixos-ci` configuration. Keep the `ci` runner, its shared token, and all
deployment workflows unchanged. Apply the updated host configuration to remove
the failed service from the deployed system.

## Rationale

The successful host runner already serves every current workflow. Keeping an
unregistered runner adds a failing activation unit and an unused runtime, with
no deployment benefit.

## Consequences

- `nixos-ci` runs only the `ci` (`host:host`) Forgejo runner.
- The runner-token secret remains because `ci` still needs it.
- The desired configuration has changed; the host remains on its previous
  generation until the user applies the configuration.
- This supersedes the separate-container-runner rationale in
  `DECISIONS.md` (2026-11-10 — Automatic deployment of llamaswap-rocm via
  Forgejo Actions).
