# ADR 0010 — shared host boilerplate lives in plain common files

**Date**: 2026-12-07

**Status**: Proposed.

## Context

Every `hosts/*/configuration.nix` repeated the same blocks: the SSH public keys
(six keys, ~35 authorizations across 11 files),
`nix.settings.experimental-features = ["nix-command" "flakes"]` (identical in
all 11) and the CLI tools `tree git curl wget magic-wormhole` (in every host,
with per-host extras inserted at different positions, and split between
`users.users.<name>.packages` and `environment.systemPackages`).

## Decision

1. `common/ssh-keys.nix` is a plain attrset of the shared keys, named after the
   comment each key carries (`poposOct2024`, `nixosCiMay2026`, `ibuki`, `pablo`,
   `nixosN8nSep2026`, `deployRunner`). Each host lists the subset it authorizes,
   in the order it always used; a key only one host should carry stays in that
   host's file.
2. `common/base-packages.nix` is a function `{pkgs, extra ? []}` returning
   `tree git curl wget magic-wormhole ++ extra`: one canonical order, extras
   appended. An earlier draft preserved each host's exact order through
   `before`/`after` slots; the user chose the reorder, so package order is now
   uniform and five hosts evaluate a new `toplevel.drvPath` (the order feeds
   the user-profile derivation). The package *set* per host is unchanged —
   verified by sorted `systemPackages`/`userpkgs` hashes on all 11 configs.
   `users.*.packages` vs `environment.systemPackages` stays a per-host choice —
   the 2026-07-26 decision on `systemPackages` is untouched.
3. `nix.settings.experimental-features` moves into `common/config/default.nix`,
   which every host already imports. `nix.settings.trusted-users` stays per
   host: each names a different user (llamaswap names both of its).

## Rationale

The subsets differ per host, so a single shared list would either drop keys or
grant them to hosts that never had them — a wrong merge breaks SSH access. Named
keys keep each host's list explicit while the ~150-character base64 blobs have
one owner. Evaluation on `nixos-ci` proved the change neutral: all 11
`nixosConfigurations` evaluate, and sorted package sets match HEAD exactly.

## Consequences

- Rotating or adding a shared key is a one-file change; a host opts in by name.
- A new host copies the `let sshKeys = …; basePackages = …;` pair and picks its
  subset — the pattern is now the convention for `hosts/*/configuration.nix`.
- `system.stateVersion = "26.05"` and `extraGroups = ["wheel"]` remain per host;
  they are identical today but were left alone as out of scope.
