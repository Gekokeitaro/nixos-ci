# ADR 0013 — the factory runs as a second uid, fenced apart from the battery

**Date**: 2026-12-11

**Status**: Proposed. Not deployed, not measured on the host.

## Context

The factory's phases need the internet — search and documentation — and the
battery must not have it, or every measurement taken after the change stops being
comparable with the ones taken before it. Today both would run as `pi-runner`,
whose fence (ADR 0012, chain `PI-RUNNER-OUT`) admits the gateway
`192.168.18.28:20128` and nothing else.

The fence is netfilter keyed on the **uid**, not on the unit or the slice. The
cgroup filter was measured inert on `nixos-pi-agent`: this unprivileged LXC can
load no BPF program, so `IPAddressDeny` on `pi-runner.slice` enforced nothing.
Keying on the uid is therefore the only mechanism that works here, and it matches
one actor: a second policy needs a second uid.

## Decision

1. A new system user `pi-factory` runs `pi-run task`. `pi-runner` keeps the
   battery and its closed fence, unchanged.
2. `pi-factory` gets its own chains, `PI-FACTORY-OUT` and `PI-FACTORY-OUT6`,
   installed by `pi-fence` in the same order as the run fence: replies for
   established connections, then loopback, the gateway
   `192.168.18.28:20128/tcp`, DNS (UDP and TCP 53) to the resolver the container
   already uses (`192.168.18.1`, and its link-local v6 neighbour `fe80::101`),
   TCP 443 to any destination **outside** `192.168.18.0/24`, then a single
   `REJECT`. The LAN stays closed on every other port, and 20128 is reachable on
   the gateway alone.
3. The battery's fence is unchanged, and `pi-fence-check` keeps proving it: the
   gateway answers a socket opened as `pi-runner` and `192.168.18.11:8080` does
   not.
4. The factory's web tool is `pi-web-access`, installed into its own agent
   directory. The run user has no npm access and no packages today, so this is
   also the first package to enter a closed agent home.
5. The tool's content is untrusted. The phase may write `work/` — which lands —
   and comment, so the existing mitigations stand unchanged: the run user holds
   no credentials (the Forgejo token belongs to `pi-land`), and `pi-land` refuses
   a diff that touches `.git/`, `AGENTS.md` or `.forgejo/`.
6. The model choice and the phase prompts are unchanged.

## Rationale

One uid per network policy is what the mechanism costs: the fence cannot be
narrowed per unit, so a shared uid would either open the battery to the internet
or close the factory to it. Two chains beside `PI-RUNNER-OUT`/`OUT6` reuse the
install order, the fail-closed-by-order rule and the verifier shape ADR 0012
settled; nothing new has to be invented, only seeded.

The 443 allowance is the narrowest that lets search and documentation work. It
is scoped by a negated destination — `192.168.18.0/24` is excluded — because that
subnet is what this host is surrounded by: llama-swap, Forgejo, a router's own
pages. A factory that can dial it is a factory that can reach a service with
model-authored requests. The only LAN exceptions are the two answers without
which nothing runs: the resolver on 53 and the gateway on 20128.

## Consequences

- **Two uids to seed and to keep in sync.** Every fence change now has to be
  reasoned twice, and a uid missing from a chain fails open for that actor until
  someone notices.
- **The LAN is closed except on 53 and 20128.** The 443 rule carries a negated
  destination, so an HTTPS service on the LAN is still unreachable; the cost is
  that a future LAN service a phase legitimately needs must be named in the
  chain, the way the gateway is.
- The battery's numbers stay comparable, which is the whole point: its uid, its
  chain and its check are untouched.
- `pi-web-access` is the first package in a closed agent directory, so the run
  user's Nix profile becomes part of what has to be applied, not just written.
- A second chain means `pi-fence-check` has to grow a probe for `pi-factory`, in
  the same shape as the run user's: what must answer and what must refuse.
