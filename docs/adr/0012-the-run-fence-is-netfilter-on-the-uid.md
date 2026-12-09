# ADR 0012 — the run fence is netfilter keyed on the uid, not a slice property

**Date**: 2026-12-09

**Status**: Accepted by the user on 2026-12-09. Written and proven on the host by hand; the
`deploy-pi-agent` dispatch is owed. It supersedes the 2026-12-06 refactor that replaced the
`iptables` chain with `IPAddressDeny` on `pi-runner.slice`.

## Context

Gate B1 measured the slice property on `nixos-pi-agent` and it enforced nothing. From inside
`pi-runner.slice`, as the run user: `192.168.18.28:20128` connected (as designed) **and so did
`192.168.18.11:8080` and `1.1.1.1:53`**. Three controls ruled out a mistuned setting rather than an
absent mechanism: a plain service with `IPAddressDeny=any IPAddressAllow=1.1.1.1` still reached
`.28`; a service with `IPAddressDeny=192.168.18.28` alone still reached `.28`; and
`SocketBindDeny=any` — the other cgroup-BPF feature — let `1.1.1.1:53` through. Restarting the
slice changed nothing and systemd 262 logged no attach failure even at debug level.

`bpftool feature probe`, run as container root, closed the cause: `bpf() syscall is available` but
every program type, `cgroup_skb` included, is `NOT available`, and listing attached programs is
`Operation not permitted`. This is an unprivileged LXC (`uid_map 0 100000 65536`); the kernel asks
the **initial** user namespace for `CAP_BPF`, and container root holds capabilities in its own
namespace only. No `lxc.*` setting closes that gap short of `unprivileged: 0`, which `AGENTS.md`
forbids for every host. **Every run so far, the 2026-12-08 CORE included, was unfenced.**

## Decision

1. The fence is an `OUTPUT` chain `PI-RUNNER-OUT` reached by
   `-m owner --uid-owner pi-runner`, holding two accepts (loopback, and
   `${piRunner.gateway}:20128/tcp`) above a single `REJECT`. It is installed by
   `systemd.services.pi-fence`, a oneshot.
2. It fails closed by order, not by a trap: the chain holds its reject before anything jumps to it,
   and the jump goes in before the accepts. A half-finished install leaves the uid closed; a dead
   install leaves a closed door.
3. `pi-fence-check` proves it with a socket opened as the run user — the gateway must answer,
   `192.168.18.11:8080` and `1.1.1.1:53` must not — and `pi-run` refuses to start while it fails.
   `deploy-pi-agent.yml` verifies the unit is active and the check passes before it trusts the
   switch.
4. The slice keeps no `IPAddressDeny`. It remains as where a run lives (lock, record, cgroup);
   it is no longer the boundary.
5. The check is never a grep of `iptables -S`.

**Amendment, 2026-12-09 (same day):** the coverage the first cut left out, now closed. `ip6tables`
gets its own chain `PI-RUNNER-OUT6` (reject for the uid, loopback allowed) because this container has
no global IPv6 but keeps `fe80::/64` on `eth0` — every L2 neighbour the v4 chain closes was still
reachable over v6. `pi-fence-check` also proves the gateway's *port* (20128 answers, 22 does not, so
a rule allowing the whole address cannot pass) and that loopback stays open in both families
(`127.0.0.1:22`, `::1:22`), which is what shows the accepts sit above the reject. IPv6 has no socket
probe — no global address means no destination that answers — so the unit asserts that chain and its
jump with `ip6tables -C`, which matches the rule rather than its printed spelling. The unit orders
after `sshd.service`, since the loopback control is the host's own 22.

**Amendment 3, 2026-12-09 — replies, or the fence answers nobody.** `-m owner` matches the uid of
the socket a packet belongs to, so a *response* to a connection the uid accepted also travels the
chain — and the REJECT killed it. `coreapi`, fenced, accepted the SYN from n8n and never answered:
the SYN-ACK left with `coreapi`'s uid, hit the chain, and was refused. The symptom was a timeout at
`.24:8097` from `.22`, with `curl` from the host itself returning 200 because loopback is allowed;
every earlier acceptance test went over loopback, which is why it looked healthy for hours. Each
chain now starts with `-m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`, asserted with `-C` in
the unit, and the allowlist is about who the uid may dial, not about who may dial it.

**Amendment 2, 2026-12-09 — the fence is not only the run's.** The run user is the one that executes
model-authored code, but two other uids parse untrusted input and were unfenced: `coreapi` (HTTP,
reachable from n8n with a token) and `pi-land` (issue/PR text, plus the push token). Each now has the
same shape — one chain per uid, reject installed first, loopback allowed — with the whole of its
egress named in `piRunner.extraFences`: `192.168.18.11:8080` for `coreapi`, `192.168.18.31:3000` for
`pi-land`. Each is probed as its own uid, so an address that moves fails `pi-fence` instead of
silently cutting the actor off, and `coreapi.service` requires the unit: a fence that fails keeps the
API down rather than leaving the occupancy gate blind and answering 202 over a running battery.
Measured the same day: `coreapi` reached llama-swap and nothing else while `/readyz` stayed 200;
`pi-land` reached Forgejo and nothing else; `pi-runner` kept its own chain. What remains unfenced by
design is root (it needs everything) and the login user (it is a person).

## Rationale

Netfilter works inside this container because the container owns its network namespace with
`NET_ADMIN`; the input chain `nixos-fw` and the `coreapi` 8097 rule are live proof. Keying on the uid
also covers what the slice property never did: `bwrap` children, and a `sudo -u pi-runner` started
outside the slice — there is no launch path around it, which removes the class of bypass that a
per-unit property always had. Matching the port as well tightens it further: the gateway answers on
20128 alone, where the property allowed the whole address.

The three bugs that killed the previous chain were in the chain's *install order* and its
*verifier*, not in netfilter: the jump going in before the reject, an `ERR` trap whose last command
succeeded, and a check that required the last rule to end at `-j REJECT` when iptables appends
`--reject-with`. Order, the absence of a trap, and a functional check remove all three, and each is
written down in the module where the next editor will be tempted to "simplify" it back.

The alternative — `bwrap --unshare-net` plus a proxy to the gateway — was rejected as the first
step: it needs a proxy process kept alive and measured, and the uid chain delivers the same boundary
for a tenth of the moving parts. It stays the option if a uid escape is ever demonstrated.
