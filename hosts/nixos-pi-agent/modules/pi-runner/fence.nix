# `pi-fence`: the netfilter chain that decides what a run may reach. The values and the socket probe
# live in `lib/fence.nix`; this file installs them and proves them.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piRunner;
  fence = import ./lib/fence.nix {inherit cfg lib pkgs;};
in {
  config = lib.mkIf cfg.enable {
    # Installed for root beside `pi-run` and `pi-cage`: gate B1 probes the fence as
    # `sudo -u pi-runner pi-fence-check`, and the unit below calls it by absolute path.
    environment.systemPackages = [fence.fenceCheck];

    # The fence, as netfilter rather than a slice property: this unprivileged LXC can load no BPF
    # program at all (gate B1, 2026-12-09: `bpftool feature probe` — `cgroup_skb` NOT available), so
    # `IPAddressDeny` on the slice was decoration. These rules live in the container's own network
    # namespace, which it owns, so they need no privilege it lacks — and they key on the uid, so they
    # cover `bwrap` children and a `sudo -u pi-runner` started outside the slice alike.
    #
    # Fail closed by order, not by a trap: the chain holds its single reject before anything jumps to
    # it, so a failure half way leaves the uid closed rather than open. The jump goes in before the
    # accepts for the same reason — a dead install then leaves a closed door, and `pi-fence-check`
    # turns that into a failed unit with a name in it instead of a silent one.
    #
    # It is a service of its own and not `networking.firewall.extraCommands` because these are OUTPUT
    # rules, and tying them to `firewall.enable` would switch the sandbox off with the input policy.
    systemd.services.pi-fence = {
      description = "Fence the pi-runner uid to ${cfg.gateway}:${fence.gatewayPort}";
      wantedBy = ["multi-user.target"];
      # `sshd.socket`, not `sshd.service`: this host's sshd is socket-activated, and the check's
      # loopback control is port 22 — the socket is what answers it.
      after = ["network.target" "sshd.socket"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [pkgs.iptables pkgs.util-linux pkgs.coreutils fence.fenceCheck fence.fenceExtra];
      script = ''
        set -eu
        chain=${fence.chain}
        chain6=${fence.chain6}

        # IPv4: the chain holds its reject before the jump, and the jump before the accepts.
        iptables -w 5 -N "$chain" 2>/dev/null || iptables -w 5 -F "$chain"
        iptables -w 5 -A "$chain" -j REJECT --reject-with icmp-port-unreachable

        # Replies first, and this is the rule that was missing. `-m owner` matches the uid of the
        # socket a packet comes from, so a *response* to a connection the uid accepted travels this
        # chain too: without this line `coreapi` answers nothing from the LAN (measured 2026-12-09,
        # n8n timing out on `.24:8097` while `curl` from the host itself worked, because loopback was
        # allowed). `ESTABLISHED,RELATED` keeps the allowlist about *who a uid may dial*, not about
        # who may dial it.
        iptables -w 5 -I "$chain" 1 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

        iptables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain" 2>/dev/null ||
          iptables -w 5 -A OUTPUT -m owner --uid-owner pi-runner -j "$chain"

        # Inserted above the reject; the order between the two accepts does not matter. Loopback stays
        # open because `pi` and node open local sockets even when every model id is an address.
        iptables -w 5 -C "$chain" -o lo -j ACCEPT 2>/dev/null ||
          iptables -w 5 -I "$chain" 1 -o lo -j ACCEPT
        iptables -w 5 -C "$chain" -d ${cfg.gateway}/32 -p tcp --dport ${fence.gatewayPort} -j ACCEPT 2>/dev/null ||
          iptables -w 5 -I "$chain" 1 -d ${cfg.gateway}/32 -p tcp --dport ${fence.gatewayPort} -j ACCEPT

        # IPv6: the same shape, with loopback as its only accept. This container has no global v6, so
        # nothing here names a destination — but `fe80::/64` on `eth0` puts every L2 neighbour the v4
        # chain blocks back in reach, and that is the hole this half closes.
        ip6tables -w 5 -N "$chain6" 2>/dev/null || ip6tables -w 5 -F "$chain6"
        ip6tables -w 5 -A "$chain6" -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w 5 -I "$chain6" 1 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        ip6tables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain6" 2>/dev/null ||
          ip6tables -w 5 -A OUTPUT -m owner --uid-owner pi-runner -j "$chain6"
        ip6tables -w 5 -C "$chain6" -o lo -j ACCEPT 2>/dev/null ||
          ip6tables -w 5 -I "$chain6" 1 -o lo -j ACCEPT

        # The v6 half cannot be measured with a socket here (no answering v6 peer), so it is asserted
        # with `-C`, which matches the rule itself rather than what `-S` prints — the spelling trap
        # that made a correct rule read as missing is not in play.
        ip6tables -w 5 -C "$chain6" -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain6"

        # The reply rule is asserted on both families: it is the one whose absence makes a fenced
        # service answer nobody, and nothing on this host can tell that apart from a healthy fence
        # over loopback. Cheap, semantic, and it fails the unit instead of the caller.
        iptables -w 5 -C "$chain" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        ip6tables -w 5 -C "$chain6" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

        # As the run user: the owner match is what is being tested, and root's own reachability is
        # not evidence about it. Absolute path, because `--reset-env` empties PATH before exec and
        # setpriv then cannot find the name — that is what failed the first deploy at status 127.
        setpriv --reuid=pi-runner --regid=pi-runner --clear-groups --reset-env ${fence.fenceCheck}/bin/pi-fence-check

        # Then the uids that are fenced beside the run user, each with its own chain and its own
        # socket probe. Empty list, nothing to run.
        ${fence.fenceExtra}
      '';
    };
  };
}
