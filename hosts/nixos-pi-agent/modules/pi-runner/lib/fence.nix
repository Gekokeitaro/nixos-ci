# The fence's own values: the port, the chain names, the socket probe and the chains generated for
# the uids fenced beside the run user. They live here, not in `fence.nix`, because two modules need
# the same derivation: `fence.nix` installs it in `pi-fence` and on root's PATH, and `run.nix` puts
# `pi-fence-check` on the run's PATH.
{cfg, lib, pkgs}: let
  # The fence's own constants. The address is `piRunner.gateway` (host data, from `INFRA.md`); the
  # port is the gateway's. The chain names are constants because the installer, the checker and
  # anything a person greps must agree on them. Two chains because `iptables` sees IPv4 alone: this
  # container has no global IPv6 but it does have `fe80::/64` on `eth0`, so the L2 neighbours the
  # v4 chain closes are still reachable over v6 without the second one.
  gatewayPort = "20128";
  chain = "PI-RUNNER-OUT";
  chain6 = "PI-RUNNER-OUT6";

  # The fence, checked the only way a fence can be checked: by opening a socket as the run user and
  # reading the answer. Nothing here greps `iptables -S` — a correct fence once read as missing
  # because iptables appends `--reject-with` to what it prints, and the trap that trusted that
  # reading closed the chain and stopped a deploy at status 4.
  #
  # Both directions, and all four cases that can be wrong: the gateway must answer on its port and
  # **not** on another one (a fence that allowed the whole address would pass a port-blind check);
  # the LAN and the internet must not; and loopback must, which is what proves the accepts are above
  # the reject rather than behind it. The loopback target is the host's own `sshd`, so a host whose
  # `sshd` is down cannot start a run — loud and true, where a silent skip would be neither.
  #
  # IPv6 has no functional probe: with no global address there is no destination that answers to
  # prove it closed, and a link-local neighbour may simply be silent. The unit asserts that chain
  # with `ip6tables -C`, which matches the rule semantically, and `pi-fence-check` proves the v6
  # loopback accept still works.
  #
  # The probe is `lib/pi-fence-check.sh`, verbatim; `@GATEWAY@`, `@PORT@` and the two store paths are
  # the values this string used to interpolate.
  fenceCheck = pkgs.writeShellApplication {
    name = "pi-fence-check";
    runtimeInputs = [pkgs.bash pkgs.coreutils];
    text = lib.replaceStrings
      ["@GATEWAY@" "@PORT@" "@COREUTILS@" "@BASH@"]
      [cfg.gateway gatewayPort "${pkgs.coreutils}" "${pkgs.bash}"]
      (builtins.readFile ./pi-fence-check.sh);
  };

  # Fences for the uids that are not the run user but must not roam the LAN either. `coreapi` parses
  # untrusted HTTP and needs llama-swap alone; `pi-land` parses untrusted repo text and needs Forgejo
  # alone. One chain per entry, the same shape and the same order as the run fence, installed and
  # probed by the same unit — probed as that uid, so a rule that only exists on paper fails the unit
  # instead of leaving the uid open. An empty list generates nothing.
  fenceExtra = pkgs.writeShellScript "pi-fence-extra" (
    lib.concatMapStrings (f:
      ''
        chain="PI-FENCE-${f.name}"
        uid="${f.user}"
        gid=$(id -g "$uid")
        chain6="''${chain}6"

        iptables -w 5 -N "$chain" 2>/dev/null || iptables -w 5 -F "$chain"
        iptables -w 5 -A "$chain" -j REJECT --reject-with icmp-port-unreachable
        # Replies to connections this uid accepted, before anything else: `-m owner` matches the
        # socket's uid, so without this the uid answers nobody (the 2026-12-09 n8n timeout).
        iptables -w 5 -I "$chain" 1 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        iptables -w 5 -C OUTPUT -m owner --uid-owner "$uid" -j "$chain" 2>/dev/null ||
          iptables -w 5 -A OUTPUT -m owner --uid-owner "$uid" -j "$chain"
        iptables -w 5 -C "$chain" -o lo -j ACCEPT 2>/dev/null ||
          iptables -w 5 -I "$chain" 1 -o lo -j ACCEPT

        ip6tables -w 5 -N "$chain6" 2>/dev/null || ip6tables -w 5 -F "$chain6"
        ip6tables -w 5 -A "$chain6" -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w 5 -I "$chain6" 1 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        ip6tables -w 5 -C OUTPUT -m owner --uid-owner "$uid" -j "$chain6" 2>/dev/null ||
          ip6tables -w 5 -A OUTPUT -m owner --uid-owner "$uid" -j "$chain6"
        ip6tables -w 5 -C "$chain6" -o lo -j ACCEPT 2>/dev/null ||
          ip6tables -w 5 -I "$chain6" 1 -o lo -j ACCEPT
        iptables -w 5 -C "$chain" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        ip6tables -w 5 -C "$chain6" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

        ${lib.concatMapStrings (a: let
            host = lib.head (lib.splitString ":" a);
            port = lib.last (lib.splitString ":" a);
          in ''
            iptables -w 5 -C "$chain" -d ${host} -p tcp --dport ${port} -j ACCEPT 2>/dev/null ||
              iptables -w 5 -I "$chain" 1 -d ${host} -p tcp --dport ${port} -j ACCEPT
            # Retried: the same blip that once failed the run fence's gateway probe would fail this
            # install and, with it, the switch.
            reachable=
            for _ in 1 2 3; do
              if ${pkgs.util-linux}/bin/setpriv --reuid="$uid" --regid="$gid" --clear-groups --reset-env \
                ${pkgs.coreutils}/bin/timeout 3 ${pkgs.bash}/bin/bash -c 'exec 3<>/dev/tcp/${host}/${port}' 2>/dev/null; then
                reachable=1
                break
              fi
              ${pkgs.coreutils}/bin/sleep 2
            done
            [ -n "$reachable" ] ||
              { echo "fence: $uid cannot reach ${a} — the fence now blocks its own work" >&2; exit 1; }
          '')
          f.allow}

        if ${pkgs.util-linux}/bin/setpriv --reuid="$uid" --regid="$gid" --clear-groups --reset-env \
          ${pkgs.coreutils}/bin/timeout 3 ${pkgs.bash}/bin/bash -c 'exec 3<>/dev/tcp/1.1.1.1/53' 2>/dev/null; then
          echo "fence: $uid still reaches 1.1.1.1:53 — chain $chain is not applying" >&2
          exit 1
        fi
        echo "fence: $uid -> ${lib.concatStringsSep ", " f.allow}, everything else refused"
      '')
      cfg.extraFences
  );
in {
  inherit gatewayPort chain chain6 fenceCheck fenceExtra;
}
