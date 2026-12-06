# The closed run host's contract: who a run is, where its writes go, and what it may reach.
#
# `pi-run` (the wrapper that starts a battery as `pi-runner`) and the cage it runs in are not here
# yet: gate A2 of session 10 decides how a run is launched before its argv is written. What is
# here does not depend on that choice — the uid, the directories, the harness copy, and the fence.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piRunner;
  root = "/var/lib/pi-agent";
  harness = "${root}/harness";

  # The only destination a run may open. The cage passes `--unshare-net` nowhere, so this rule is
  # the network half of the sandbox, not the firewall's input policy. One binding, because a gateway
  # that moves is one line here plus `INFRA.md`.
  endpoint = "192.168.18.28:20128";
  endpointHost = lib.head (lib.splitString ":" endpoint);
  endpointPort = lib.last (lib.splitString ":" endpoint);

  # Rules of the uid's own chain, in match order: the accepts win by position, so the reject has to
  # be the last one. The name is a constant because the verifier and the installer must agree on it.
  chain = "PI-RUNNER-OUT";

  # One line and one exit status. Every unit that starts a battery runs it as `ExecStartPre=`, and a
  # person runs it to read the fence: a fence that is "supposed to be there" is no fence.
  fenceCheck = pkgs.writeShellApplication {
    name = "pi-fence-check";
    runtimeInputs = [pkgs.coreutils pkgs.gnugrep pkgs.iptables];
    text = ''
      chain=${chain}
      endpoint=${endpoint}

      fail() {
        echo "fence: pi-runner is NOT fenced ($1)" >&2
        exit 1
      }

      # The jump is what makes the chain apply; without it the chain is dead rules.
      iptables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain" 2>/dev/null ||
        fail "no jump from OUTPUT"

      rules=$(iptables -w 5 -S "$chain" 2>/dev/null | grep '^-A ' || true)
      [ -n "$rules" ] || fail "chain $chain is missing or empty"

      # First match wins, so position is the whole fence: an accept placed after the reject would
      # never be reached, and a reject that is not last would let the uid out. Read into variables
      # rather than piping into `grep -q`: that closes the pipe early, and with `pipefail` the
      # 141 would read as a broken fence.
      last=$(printf '%s\n' "$rules" | tail -n 1)
      # `iptables -S` spells out the target's default option, so a plain `-j REJECT` is printed as
      # `-j REJECT --reject-with icmp-port-unreachable`. Match the target, not the end of the line.
      case $last in
        *" -j REJECT"*) ;;
        *) fail "the last rule of $chain is not REJECT" ;;
      esac
      accepted=$(printf '%s\n' "$rules" | grep -c -- ' -j ACCEPT$' || true)
      [ "$accepted" = 2 ] || fail "expected 2 ACCEPT rules in $chain, found $accepted"

      echo "fence: pi-runner -> $endpoint (closed to everything else)"
    '';
  };
in {
  options.piRunner = {
    enable = lib.mkEnableOption "the pi runner account, its directories and its network fence";

    harnessSource = lib.mkOption {
      type = lib.types.path;
      description = ''
        The ai-tests checkout whose `battery/` is seeded into /var/lib/pi-agent/harness at boot.
        A store path is read-only and `run.sh` writes `runs/` beside itself, so the working tree is
        a copy and `battery/runs` is a symlink to the writable root.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # On PATH for the whole system: `ExecStartPre=pi-fence-check` in a future run unit, and one
    # command for a person.
    environment.systemPackages = [fenceCheck];

    # No shell, no key, no password, no home of its own beyond the run root: the account is a uid
    # and an owner, and work reaches it through `sudo -u pi-runner`, never through a login.
    users.groups.pi-runner = {};
    users.users.pi-runner = {
      isSystemUser = true;
      group = "pi-runner";
      home = root;
      shell = "/run/current-system/sw/bin/nologin";
    };

    systemd.tmpfiles.rules = [
      "d ${root} 0750 pi-runner pi-runner -"
      "d ${root}/runs 0750 pi-runner pi-runner -"
      "d ${root}/harness 0750 pi-runner pi-runner -"
      # /run, so a reboot drops a stale holder with everything else. `f` writes it 0644: the lock
      # has to be openable by whoever takes it, and the file carries no state of its own.
      "d /run/pi-agent 0755 root root -"
      "f /run/pi-agent/run.lock 0644 pi-runner pi-runner -"
    ];

    systemd.services.pi-harness-seed = {
      description = "Seed /var/lib/pi-agent/harness from the ai-tests pin";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        # Replaced wholesale: a stale test file from an older revision would be a row nobody can
        # reproduce from the pin the run records.
        rm -rf ${harness}/battery
        cp -r ${cfg.harnessSource}/battery ${harness}/battery
        chmod -R u+w ${harness}/battery
        rm -rf ${harness}/battery/runs
        ln -s ${root}/runs ${harness}/battery/runs
        chown -R pi-runner:pi-runner ${harness}
      '';
    };

    # The fence. It is a service of its own rather than `networking.firewall.extraCommands` because
    # these are OUTPUT rules and the NixOS firewall script owns INPUT (`nixos-fw`); tying them to
    # `firewall.enable` would turn the sandbox off with the input policy, which is the wrong pair.
    # `-C` first so a `nixos-rebuild switch` re-runs it without stacking duplicates.
    # Fail closed. The order below is the fence: the reject exists before the jump that applies it,
    # so the uid is either fully closed or fenced to one destination, never open. The `ERR` trap
    # covers what order cannot — an iptables that fails half way — by reducing the chain to that
    # single reject, and it stays armed through the verifier, so a fence that does not verify ends
    # closed instead of silently open.
    systemd.services.pi-runner-net = {
      description = "Fence the pi-runner uid to ${endpoint}";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [pkgs.iptables fenceCheck];
      script = ''
        set -eu
        chain=${chain}

        close() {
          # Whatever the previous attempt managed: the jump first, because a chain nothing jumps to
          # restricts nobody, then the chain cut down to one reject.
          iptables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain" 2>/dev/null ||
            iptables -w 5 -A OUTPUT -m owner --uid-owner pi-runner -j "$chain" || true
          iptables -w 5 -F "$chain" 2>/dev/null || true
          iptables -w 5 -A "$chain" -j REJECT 2>/dev/null || true
        }
        # `exit $rc`: the handler's own last command succeeds, so without it a failed install would
        # leave the unit `active` while the uid is closed.
        trap 'rc=$?; echo "fence: install failed, the uid is closed" >&2; close; exit $rc' ERR

        iptables -w 5 -N "$chain" 2>/dev/null || iptables -w 5 -F "$chain"
        iptables -w 5 -A "$chain" -j REJECT

        iptables -w 5 -C OUTPUT -m owner --uid-owner pi-runner -j "$chain" 2>/dev/null ||
          iptables -w 5 -A OUTPUT -m owner --uid-owner pi-runner -j "$chain"

        # Inserted above the reject; the order between the two accepts does not matter. Refused and
        # not dropped: a dropped packet makes `pi` wait out its own timeout, and an ERR_API that
        # took 120 s to appear reads as a slow model instead of a closed door.
        iptables -w 5 -C "$chain" -o lo -j ACCEPT 2>/dev/null ||
          iptables -w 5 -I "$chain" 1 -o lo -j ACCEPT
        iptables -w 5 -C "$chain" -d ${endpointHost}/32 -p tcp --dport ${endpointPort} -j ACCEPT 2>/dev/null ||
          iptables -w 5 -I "$chain" 1 -d ${endpointHost}/32 -p tcp --dport ${endpointPort} -j ACCEPT

        # Under the trap on purpose: a fence that installs but does not verify is a fence nobody
        # checked, and this turns it into a closed one instead of a reported one.
        pi-fence-check
      '';
    };
  };
}
