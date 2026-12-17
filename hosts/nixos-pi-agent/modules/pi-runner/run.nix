# `pi-run` and the units it lives by: the run user, its directories, the lock, the seed and the
# slice. The launcher is `lib/pi-run.sh`, verbatim; the `@NAME@` markers in it are the config values
# this module used to interpolate.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piRunner;
  root = "/var/lib/pi-agent";
  harness = "${root}/harness";
  # The lock the run holds for its whole life. Named once: `tmpfiles` creates it and the seed refuses
  # to replace the harness while a battery holds it.
  lock = "/run/pi-agent/run.lock";
  # `pi-runner`'s own `~/.pi/agent`. The run user is not the login user, and without these two
  # files `pi` starts with no provider and no model: a battery would die before it opens a socket.
  agentDir = "${root}/.pi/agent";

  # The fence's own values; `run.nix` needs the check on the run's PATH below.
  fence = import ./lib/fence.nix {inherit cfg lib pkgs;};

  # What a run may have on its PATH, named here and never inherited: a unit gets systemd's
  # `defaultPath` (coreutils, findutils, grep, sed, systemd), which has no `pi`, no `node`, no
  # `flock` and no `bwrap`. Without those four a run fails in three different ways that read as
  # model faults, and the fourth (no `flock`) does not fail at all — it skips the lock in silence.
  runPath = lib.makeBinPath (
    with pkgs; [
      bash
      coreutils
      diffutils # t06 writes cart.diff after the guarded edit
      util-linux # flock: the one-run-at-a-time lock is ''${flock -n 9} in run.sh
      systemd
      jq
      gnugrep
      gnused
      gawk
      findutils
      procps
      pi-coding-agent # `pi`, which the guard looks up from PATH when GUARD_PI is unset
      nodejs # run.sh exits 2 with "cannot find node" without it
      bubblewrap # GUARD=1 is bwrap
      git # t29 builds its fixture repository inside work/
      # What the login user's wrapper adds to `pi`s PATH for its search tool. The run gets the raw
      # package, so the same two binaries are named here instead of assumed.
      ripgrep
      fd
      fence.fenceCheck # the run refuses to start without a working fence
    ]
  );

  taskDocs = builtins.readFile ./lib/task-docs.sh;
  piRun = pkgs.writeShellScriptBin "pi-run" (
    lib.replaceStrings
    ["@ROOT@" "@LOCK@" "@SYSTEMD@" "@RUN_PATH@" "@HARNESS_REV@" "@EXTENSIONS@" "@TASK_DOCS@"]
    [
      root
      lock
      "${pkgs.systemd}"
      runPath
      cfg.harnessRev
      (builtins.toJSON cfg.extensions)
      taskDocs
    ]
    (builtins.readFile ./lib/pi-run.sh)
  );
in {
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

    # Installed for root: `pi-run` is run with `sudo`, and the launcher half re-execs inside the
    # slice from there. Never setuid — the privilege stays in the `systemd-run` line. `pi-cage`
    # sits beside it for the same reason: gate B1 probes it as `sudo -u pi-runner pi-cage …`, and
    # `pi-fence-check` for `sudo -u pi-runner pi-fence-check`. Each command is installed by its own
    # module; this list's order is `run.nix`, `cage.nix`, `fence.nix`.
    environment.systemPackages = [piRun];

    # The tmpfiles rules are in `default.nix`: a list option merges in module order, and a
    # definition one level deeper moves the whole block, and the system drv with it.

    # Everything the run root needs on disk: the harness, and the catalog its `pi` reads. The slice
    # orders after this unit, so the first boot finds both trees in place.
    systemd.services.pi-seed = {
      description = "Seed the run root: the ai-tests harness and the catalog `pi` will read";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service"];
      # `flock` below is util-linux, which a unit's default PATH does not carry: without it the
      # seed died on `flock: command not found` and left the previous harness in place.
      path = [pkgs.util-linux];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu
        # Replaced wholesale: a stale test file from an older revision would be a row nobody can
        # reproduce from the pin the run records.
        # A battery holds this lock on fd 9 for its whole life, so this is the same lock the run took,
        # not a second opinion: a pin change waits instead of swapping the tree under nine hours of
        # work. The seed fails, `is-failed pi-seed` says so, and the next boot retries.
        if ! flock -n ${lock} true; then
          echo "pi-seed: a battery holds ${lock}; refusing to replace the harness under it" >&2
          exit 1
        fi
        rm -rf ${harness}/battery
        cp -r ${cfg.harnessSource}/battery ${harness}/battery
        chmod -R u+w ${harness}/battery
        # jsdom and pi-ai live beside battery/, which is where run.sh's NODE_PATH looks for them.
        rm -rf ${harness}/node_modules
        cp -r ${cfg.harnessSource}/node_modules ${harness}/node_modules
        # Same reason as battery/: the store serves 0555/0444 and the next seed must be able to
        # replace this tree.
        chmod -R u+w ${harness}/node_modules
        # git records these 100644 and the store serves them 0444, so the copy arrives without the
        # executable bit `GUARD=1` needs on `bin/pi-guard`. Set here, once, instead of in every
        # caller that has to remember it.
        # `find … -exec` rather than a glob, and guarded, because a pin whose `bin/` is empty *or
        # missing* must not fail the seed — and with it the boot — over a directory that has nothing
        # to mark. `pi-run` is what refuses a harness without `bin/pi-guard`, with a message.
        if [ -d ${harness}/battery/bin ]; then
          find ${harness}/battery/bin -maxdepth 1 -type f -exec chmod +x {} +
        fi
        # Beside run.sh, because that is where it looks: `ROOT` is `battery/`, so a copy one level up
        # would be read by nobody and every row would still say `unknown`.
        printf '%s\n' ${cfg.harnessRev} >${harness}/battery/REVISION
        rm -rf ${harness}/battery/runs
        ln -s ${root}/runs ${harness}/battery/runs
        chown -R pi-runner:pi-runner ${harness}

        # Copied, not linked: `pi` rewrites parts of `settings.json` and a store symlink would fail
        # that write. Settings carry no secret, so they come straight from the host's config.
        install -d -o pi-runner -g pi-runner -m 0755 ${agentDir}
        install -o pi-runner -g pi-runner -m 0644 ${cfg.settingsPath} ${agentDir}/settings.json
        # `pi` discovers ~/.pi/agent/extensions/ on every start; the cage's overlay
        # shows this directory read-only, which is enough to load the extension.
        install -d -o pi-runner -g pi-runner -m 0755 ${agentDir}/extensions
        ${lib.concatMapStrings (e: "install -o pi-runner -g pi-runner -m 0644 ${e} ${agentDir}/extensions/\n") cfg.extensions}

        # The catalog is public here and the key is not, so the run user's copy is rendered with the
        # same script the login user's is: same checks, another owner and another home. SETTINGS is
        # the copy just written, not the source, because this is the file `pi` will read as
        # `pi-runner`: a wrong `settingsPath`, or a copy that did not land, must fail here instead of
        # passing on the strength of a repository file the run never sees.
        ${config.piCatalog.render}/bin/pi-render-catalog \
          ${cfg.modelsPath} ${agentDir}/settings.json pi-runner pi-runner ${agentDir}/models.json
      '';
    };

    systemd.slices."pi-runner" = {
      description = "Where a battery runs, after the fence and the seed";
      # `wants`, not `requires`: `Requires=` propagates the stop, so restarting the seed — which every
      # harness-pin change does — would stop the slice and take a run in flight with it, and an eight
      # hour battery is not worth losing to a dependency that was meant to protect it. Ordering stays,
      # so the first boot still finds both trees in place and the fence installed.
      wants = ["pi-seed.service" "pi-fence.service"];
      after = ["pi-seed.service" "pi-fence.service"];
      # No `IPAddressDeny` here. It was the fence until 2026-12-09, when gate B1 measured it inert on
      # this LXC (no cgroup BPF at all), and a boundary that reads as configured while enforcing
      # nothing is worse than none. The slice remains because `pi-run` is the only way in and it
      # identifies its own cgroup; the fence is `pi-fence.service`, keyed on the uid.
    };
  };
}
