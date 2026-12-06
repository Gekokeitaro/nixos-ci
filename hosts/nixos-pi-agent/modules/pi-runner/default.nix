# The closed run host's contract: who a run is, where its writes go, and what it may reach.
#
# `pi-run` (the wrapper that starts a battery as `pi-runner`) and the cage it runs in are not here
# yet: gate A2 of session 10 decides how a run is launched before its argv is written. What is here
# does not depend on that choice — the uid, the directories, the harness and catalog copies, and the
# network policy the slice carries.
#
# That unit owes two binaries on its `path`, and neither arrives by default: `pi`, which the guard
# looks up from `PATH` when `GUARD_PI` is unset, and `nodejs`, because `run.sh` exits 2 with "cannot
# find node" unless `NODE`, `NODE_BIN` or node on `PATH` gives it one. A unit gets systemd's
# `defaultPath` — coreutils, findutils, grep, sed, systemd — and `evaluate.sh`'s fallback is the login
# user's `~/.local/share/pi-node`, which `pi-runner` does not have. `NODE_BIN=` in the unit is the
# alternative to putting node on `path`; either way `pi` still has to be reachable.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piRunner;
  root = "/var/lib/pi-agent";
  harness = "${root}/harness";
  # `pi-runner`'s own `~/.pi/agent`. The run user is not the login user, and without these two
  # files `pi` starts with no provider and no model: a battery would die before it opens a socket.
  agentDir = "${root}/.pi/agent";

  # The run user's catalog follows the login user's: the other direction is one encrypted home and one
  # plaintext home for the same key. Derived rather than an option, because a flag that may only hold
  # one value is an invitation to hold the other one, and an assertion guarding it is a second place
  # to get the same thing wrong.
  catalogFromSops = config.piCodingAgent.useSops or false;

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

    # No defaults on purpose: the files live in the host's `./config/`, not next to this module.
    modelsPath = lib.mkOption {
      type = lib.types.path;
      description = "Catalog copied to =pi-runner='s ~/.pi/agent/models.json at boot.";
    };

    settingsPath = lib.mkOption {
      type = lib.types.path;
      description = "Settings copied to =pi-runner='s ~/.pi/agent/settings.json at boot.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Declared here rather than left to the host, because nothing else would: `pi-seed` stops writing
    # the file the moment `useSops` turns on, and an entry nobody wrote leaves `pi` with no catalog.
    # Same key and same file as the login user's copy, with its own path and owner, so one rotation
    # covers both.
    sops = lib.mkIf catalogFromSops {
      secrets.pi-runner-models = {
        key = "pi-agent/models.json";
        sopsFile = config.piCodingAgent.sopsFile;
        path = "${agentDir}/models.json";
        owner = "pi-runner";
        group = "pi-runner";
        mode = "0400";
        # A rotation replaces the file under a running system, so the check that it parses and still
        # has `llama-swap` has to run again now and not at the next boot. Restarting the seed is safe
        # here: the slice only `wants` it, so a run in flight is left alone.
        restartUnits = ["pi-seed.service"];
      };
    };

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
      # Same layout the login user has, because `pi` installs the four `settings.json` packages under
      # the npm prefix and looks for them there: a run must read its own copy, not another home's.
      "d ${agentDir}/npm 0755 pi-runner pi-runner -"
      # /run, so a reboot drops a stale holder with everything else. `f` writes it 0644: the lock
      # has to be openable by whoever takes it, and the file carries no state of its own.
      "d /run/pi-agent 0755 root root -"
      "f /run/pi-agent/run.lock 0644 pi-runner pi-runner -"
    ];

    # Everything the run root needs on disk: the harness, and the catalog its `pi` reads. The slice
    # requires this unit, so nothing runs before both are there.
    systemd.services.pi-seed = {
      description = "Seed the run root: the ai-tests harness and the catalog `pi` will read";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service"];
      # `jq` only to read the catalog back. The seed runs with systemd's `defaultPath`, which has no
      # JSON parser in it, and the file it just wrote is the one thing that must not be trusted.
      path = [pkgs.jq];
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

        # Copied, not linked: `pi` rewrites parts of `settings.json` and a store symlink would fail
        # that write. Settings carry no secret, so they always come from the host's config.
        install -d -o pi-runner -g pi-runner -m 0755 ${agentDir}
        install -o pi-runner -g pi-runner -m 0644 ${cfg.settingsPath} ${agentDir}/settings.json
      ''
      + lib.optionalString (!catalogFromSops) ''
        # The catalog carries the API key: with `catalogFromSops` the secret owns this path and this
        # line must not exist, or the seed would overwrite it on the next boot.
        install -o pi-runner -g pi-runner -m 0644 ${cfg.modelsPath} ${agentDir}/models.json
      ''
      + ''
        # Read the copy back, not the source: `modelsPath` is a path this module is told, so a
        # mistyped or stale one is exactly what this unit exists to catch. Unchecked it surfaces at
        # the first prompt as `pi` with no provider — or hours later as rows that read like a model
        # fault, which is the same information, much later and blamed on the wrong thing.
        jq -e . ${agentDir}/models.json >/dev/null ||
          { echo "pi-seed: ${agentDir}/models.json is not valid JSON" >&2; exit 1; }
        jq -e '.providers["llama-swap"]' ${agentDir}/models.json >/dev/null ||
          { echo "pi-seed: ${agentDir}/models.json has no llama-swap provider" >&2; exit 1; }
      '';
    };

    # The network half of the sandbox, as a property of a slice. `IPAddressDeny` is a cgroup filter
    # the kernel applies to every process below that cgroup, `bwrap` included: nothing to install, no
    # chain to order, no verifier that can disagree. systemd documents this exact pattern — deny on a
    # higher slice, allow per service — so the fence is one unit and invents nothing: a run is
    # whatever starts with `Slice=pi-runner`, and until `pi-run` exists that is
    # `systemd-run --slice=pi-runner …`. The iptables chain this replaces cost three bugs in two
    # reviews and a half-applied deploy (`../../AGENTS.md`).
    systemd.slices."pi-runner" = {
      description = "Where a battery runs, closed to everything but ${gateway}";
      # `wants`, not `requires`: `Requires=` propagates the stop, so restarting the seed — which every
      # harness-pin change does — would stop the slice and take a run in flight with it, and an eight
      # hour battery is not worth losing to a dependency that was meant to protect it. Ordering stays,
      # so the first boot still finds both trees in place.
      wants = ["pi-seed.service"];
      after = ["pi-seed.service"];
      # What replaces the missing guarantee is the unit that starts a run, not this one: `pi-run` owes
      # `ExecStartPre=test -x ${harness}/battery/run.sh`, which fails that run loudly instead of the
      # slice silently accepting a run without a harness. A failed seed is still visible elsewhere —
      # `systemctl is-failed pi-seed`, which gate B1 reads.
      sliceConfig = {
        IPAddressDeny = "any";
        # `localhost` is the symbolic name for 127.0.0.0/8 and ::1/128. Loopback stays open because
        # `pi` and node open local sockets even when every model id is an address, and a closed
        # loopback fails in ways that read as a model fault.
        IPAddressAllow = ["localhost" gateway];
      };
    };
  };
}
