# The closed run host's contract: who a run is, where its writes go, and what it may reach.
#
# `pi-run` (the wrapper that starts a battery as `pi-runner`) and the cage it runs in are not here
# yet: gate A2 of session 10 decides how a run is launched before its argv is written. What is here
# does not depend on that choice — the uid, the directories, the harness copy, and the network
# policy the run unit carries.
{
  config,
  lib,
  ...
}: let
  cfg = config.piRunner;
  root = "/var/lib/pi-agent";
  harness = "${root}/harness";

  # The one destination a run may open. The gateway answers on 20128, but the filter below matches
  # addresses and never ports, so every port on it is reachable from a run.
  gateway = "192.168.18.28";
in {
  options.piRunner = {
    enable = lib.mkEnableOption "the pi runner account, its directories and its network policy";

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

    # The network half of the sandbox, as a property of the unit that runs a battery. `IPAddressDeny`
    # is a cgroup filter the kernel applies to every process in the unit, `bwrap` included: there is
    # nothing to install, no chain to order and no verifier that can disagree with it. The iptables
    # chain this replaces needed all three, and cost three bugs in two reviews and a half-applied
    # deploy (`../../AGENTS.md`).
    #
    # Started on demand: the caller writes `/run/pi-agent/run-<label>.sh` (root, 0755, label free of
    # spaces) and runs `systemctl start --no-block pi-battery@<label>`. The caller owns the argv on
    # purpose — this unit exists before `pi-run` decides what it is, so gate B1 measures a real unit
    # and not a promise.
    systemd.services."pi-battery@" = {
      description = "Battery run %i as pi-runner, closed to everything but ${gateway}";
      serviceConfig = {
        Type = "oneshot";
        User = "pi-runner";
        Group = "pi-runner";
        WorkingDirectory = harness;
        IPAddressDeny = "any";
        # Loopback stays open: `pi` and node open local sockets even when every model id is an
        # address, and a closed loopback fails in ways that read as a model fault.
        IPAddressAllow = ["127.0.0.0/8" "::1/128" gateway];
        ExecStart = "/run/pi-agent/run-%i.sh";
      };
    };
  };
}
