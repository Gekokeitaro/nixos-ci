# 0015 — Proxmox owns static IPv4 on verified LXCs

2026-12-15

**Context:** A DHCP lease alongside the Proxmox address gave OmniRoute two
identities. Clients and firewall rules relied on the lease. A guest hostname
cannot identify a container reliably, and ROCm and Vulkan share a host file.

**Decision:** Opt verified flake targets into `common/config/pve-static.nix`
individually. Proxmox owns the address and route; NixOS disables DHCP and
keeps both observed resolvers. Verify CTID, static network and DNS before
adding another target to [the inventory](../../INFRA.md). Leave the template
and unverified guests on their existing policy.

**Rationale:** A lease can move to another guest. Pinning both sides of the
connection to the static address keeps the source and destination rules narrow.
This supersedes only the gateway address in ADRs 0012 and 0013.
