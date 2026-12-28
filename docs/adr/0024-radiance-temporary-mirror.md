# 0024 — Fetch Radiance from the temporary read-only mirror

Date: 2026-12-28

**Context:** The Codeberg source in [ADR 0019](0019-radiance-native-rdna2.md)
is unavailable while Radiance migrates.

**Decision:** Use [radiance-ro](https://git.stilldeadco.de/radiance/radiance-ro)
for the existing revision until upstream announces its permanent repository.
When moving again, compare the unpacked tree with the pinned Git commit and
verify the new archive's flat SHA-256 before changing the package.

**Rationale:** The mirror exports a `radiance-ro/` directory. Its tarball
has a different digest, but its files and modes match the pinned Git tree.
Keeping the revision isolates the source change from runtime upgrades.
