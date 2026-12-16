# 0017 — Move only n8n database traffic to a second interface

2026-12-16

**Context:** #76 needs an isolated path while Hindsight and CI backups still
depend on the LAN. The old HBA masks admitted the entire LAN for each role.

**Decision:** Extend ADR 0015 to a gateway-free second interface. Switch the
server first, allowing both n8n paths through the firewall and per-host SCRAM
rules. Switch the n8n database destination separately.

**Rationale:** An independent client rollback preserves the same database and
avoids another shared server restart. Verify the source after Podman NAT before
considering removal of the LAN exception.
