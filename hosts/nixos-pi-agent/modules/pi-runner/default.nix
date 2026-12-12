# The closed run host's contract: who a run is, where its writes go, what it may reach, and the one
# command that starts one.
#
# `pi-run` is the only supported entry point: it takes the lock, seeds the run's record and re-execs
# itself inside `pi-runner.slice`, so the privileged part is one line in one place instead of a second
# binary somebody has to remember to use. The fence itself is `pi-fence.service`, which matches the
# uid in netfilter — not a cgroup filter, which this unprivileged LXC cannot enforce (gate B1,
# 2026-12-09) — so a `sudo -u pi-runner` command is fenced too, slice or no slice.
#
# What it does not do is decide how a run is *transported*: gate A2 of session 10 picks that (SSH,
# an HTTP surface), and `pi-run` is what any of those call.
#
# The file is split by concern, and the split changes nothing that evaluates: this one holds the
# options and the tmpfiles rules, `run.nix` holds the run user, the seed and the slice, `cage.nix`
# holds `pi-cage`, `fence.nix` holds `pi-fence`, and `lib/` holds the scripts and the fence's own
# values. The scripts are read into the store verbatim; the `@NAME@` markers in them stand for the
# config values those strings used to interpolate.
{
  config,
  lib,
  ...
}: let
  cfg = config.piRunner;
  # Named again, not shared: a `let` cannot cross module files, and the tmpfiles rules have to be
  # defined in this module (see the note on the list below).
  root = "/var/lib/pi-agent";
  lock = "/run/pi-agent/run.lock";
in {
  # The merge order of a list option runs the other way through an import list: with this order,
  # `environment.systemPackages` is `pi-run`, `pi-cage`, `pi-fence-check`, each installed by its own
  # module. Reversing these lines reorders that list.
  imports = [
    ./fence.nix
    ./cage.nix
    ./run.nix
  ];

  options.piRunner = {
    enable = lib.mkEnableOption "the pi runner account, its directories and its network policy";

    harnessSource = lib.mkOption {
      type = lib.types.path;
      description = ''
        The packaged ai-tests tree whose `battery/` and `node_modules/` are seeded into
        /var/lib/pi-agent/harness at boot. A store path is read-only and `run.sh` writes `runs/`
        beside itself, so the working tree is a copy and `battery/runs` is a symlink to the
        writable root.
      '';
    };

    # The pin as a value, not as a guess: the seed writes it to `battery/REVISION` beside `run.sh`,
    # where that script looks, and `pi-run` records it in `meta.json`, because the seeded tree has no
    # `.git` and `git rev-parse` would answer `unknown` — a meta that cannot name the harness it ran
    # explains nothing later.
    harnessRev = lib.mkOption {
      type = lib.types.str;
      description = "The ai-tests revision this host pins; written to battery/REVISION and recorded in every run's meta.json.";
    };

    # No defaults on purpose: the files live in the host's `./config/`, not next to this module.
    modelsPath = lib.mkOption {
      type = lib.types.path;
      description = ''
        The catalog, with no API key. The seed splices the key in at boot and writes
        =pi-runner='s ~/.pi/agent/models.json 0400.
      '';
    };

    settingsPath = lib.mkOption {
      type = lib.types.path;
      description = "Settings copied to =pi-runner='s ~/.pi/agent/settings.json at boot.";
    };

    # Files copied into the run user's ~/.pi/agent/extensions/, the directory `pi`
    # discovers on its own. A copy rather than `-e`: npm from a run is a dependency on the
    # network the sandbox is meant to deny, and the cage sees the seeded agent dir, so no
    # flag has to reach run.sh.
    extensions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Extension files copied to the run user's ~/.pi/agent/extensions/ at boot.";
    };

    # Host data, not module data: `INFRA.md` owns the addresses, so the module is told this one.
    gateway = lib.mkOption {
      type = lib.types.str;
      description = "The one address a run may reach, and the only one the fence allows.";
    };

    # Uids that are not the run user but are fenced too: `coreapi` (untrusted HTTP, llama-swap only)
    # and `pi-land` (untrusted repo text, Forgejo only). Each entry is one chain, installed and
    # probed by `pi-fence` as that uid; `allow` is the whole of its egress besides loopback.
    extraFences = lib.mkOption {
      default = [];
      description = ''
        Uids fenced beside the run user: `name` (the chain suffix), `user`, and `allow`, a list of
        `address:port` the uid may still reach. An empty list disables the extra chains.
      '';
      type = lib.types.listOf (lib.types.submodule {
        options = {
          name = lib.mkOption {type = lib.types.str;};
          user = lib.mkOption {type = lib.types.str;};
          allow = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
          };
        };
      });
    };
  };

  # A list option merges in module order, and that order follows where the definition is imported:
  # the same list defined in a child of this module lands in a different place, and the system drv
  # with it. So the rules stay here, where they were before the split.
  config = lib.mkIf cfg.enable {
    systemd.tmpfiles.rules = [
      "d ${root} 0750 pi-runner pi-runner -"
      # Group-writable: coreapi's slug gate renames a finished runs/<slug> aside
      # before a second launch would mix two attempts in one folder, and it does
      # that as the coreapi user through its pi-runner group membership.
      # `90d` is an age like `meta`'s: a battery folder that old is deleted with its
      # contents; `measurements/` in the ai-tests repo stays the durable record.
      "d ${root}/runs 0770 pi-runner pi-runner 90d"
      # A factory task's clone and work/ live under work/<task>/, written by the run
      # user inside the cage and landed by pi-land, which reaches it through the
      # pi-runner group — the same 0770 shape as runs/. `90d` ages a whole task dir
      # (clone, sessions, unpublished handoff) like runs/ and meta/; Forgejo is the
      # durable store, so what outlives the window should already be commented.
      "d ${root}/work 0770 pi-runner pi-runner 90d"
      # Scratch inside each task dir: work/ is emptied every boot (a reboot kills
      # the run anyway, and pi-run task re-wipes it per phase) and tmp/ ages out
      # after a week. sessions/ and handoff/ keep until the task dir itself ages.
      "D ${root}/work/*/work 0770 pi-runner pi-runner -"
      "d ${root}/work/*/tmp 0770 pi-runner pi-runner 7d"
      # `pi-run`'s own record of each run: one folder per start, holding `meta.json` and the console.
      # `90d` is an age, applied by `systemd-tmpfiles-clean.timer` and not by the boot pass: a folder
      # that old is deleted with its contents. The rows those runs wrote are under `runs/` and stay.
      "d ${root}/meta 0750 pi-runner pi-runner 90d"
      "d ${root}/harness 0750 pi-runner pi-runner -"
      # pi-cage's three writable dirs; the script mkdir -p's them for a caller that is not
      # pi-runner, this just keeps the owner right on a fresh boot.
      "d ${root}/cage 0750 pi-runner pi-runner -"
      # /run, so a reboot drops a stale holder with everything else. `f` writes it 0644: the lock
      # has to be openable by whoever takes it, and the file carries no state of its own.
      "d /run/pi-agent 0755 root root -"
      "f ${lock} 0644 pi-runner pi-runner -"
    ];
  };
}
