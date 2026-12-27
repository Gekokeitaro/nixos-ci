{
  pkgs,
  ...
}: let
  # The harness the run host executes: `battery/` from this revision, seeded at boot. Pinned the way
  # `llamaBenchRunner` is — revision plus hash — because a fixed-output derivation needs no network
  # on a rebuild and two machines that build it get one store path. A revision rather than a branch,
  # because a run's `meta.json` quotes the harness it ran, and a branch would make two runs of one
  # battery incomparable.
  # Named once: `fetchgit` needs it, `pi-run` records it in a run's `meta.json` — the seeded tree
  # has no `.git`, so `git rev-parse` there would answer `unknown` — and the harness package bakes
  # it into `battery/REVISION`.
  #
  # `6c0f3bb` carries the merge gate's review sync, `comment -spec`, the symlink refusals and the
  # token out of git's argv (`ai-tests`, 2026-12-11); its fetchgit SRI was taken with
  # `nix-prefetch-git` on `nixos-ci`. `packages/ai-tests-harness`'s `pnpmDeps` hash still holds:
  # `pnpm-lock.yaml` did not change since `a6b8135`. The pin still has to stay fetchable — a
  # revision GitLab does not have fails the fetch on rebuild.
  # `nix-prefetch-git` (command in this host's AGENTS.md) prints the SRI for the next bump.
  # Paste rev and hash together; never one of them. Both live in `ai-tests-pin.nix`,
  # shared with the `ai-tests-harness` flake package.
  aiTestsPin = import ./ai-tests-pin.nix {inherit pkgs;};
  aiTestsRev = aiTestsPin.rev;
  aiTests = aiTestsPin.src;

  # The runnable harness: `battery/` plus the `node_modules` (jsdom, pi-ai) `run.sh` resolves
  # through NODE_PATH, `REVISION` baked in and `runs` linked to the run root. The seed copies
  # `battery/` and `node_modules/` into /var/lib/pi-agent/harness because the run writes beside
  # itself; the store path itself stays read-only.
  aiTestsHarness = import ./packages/ai-tests-harness {
    inherit pkgs;
    src = aiTests;
    rev = aiTestsRev;
  };

  # The HTTP surface n8n calls, from the same pin as the harness it execs.
  coreapiPkg = import ./packages/coreapi { inherit pkgs; src = aiTests; };

  # The deterministic landing step for a factory phase, same pin again: it is the
  # only piece allowed to push, so it shares the revision everything else runs.
  piLandPkg = import ./packages/pi-land { inherit pkgs; src = aiTests; };

  # The loop detector the harness classifies as `blocked`. The run user cannot reach
  # npm through the slice, so the extension is copied into each agent's
  # `~/.pi/agent/extensions/`, the directory pi discovers; the login user gets the same
  # copy instead of an npm package.
  piLoopPolice = import ./packages/pi-loop-police { inherit pkgs; };
  piLoopCapture = import ./packages/pi-loop-capture { inherit pkgs; };

  # The write/edit path containment for caged runs (issue #108): refuses
  # `write`/`edit` targets outside the SANDBOX_* dirs the cage exports.
  # Runner-only — the login user has none of those vars, so the extension
  # would be inert in the interactive session anyway.
  piWriteGuard = import ./packages/pi-write-guard { inherit pkgs; };

  # loop-police reads its config next to the extension file, so this JSON lands in
  # each agent's ~/.pi/agent/extensions/ through the same `extensions` lists as the
  # .ts itself. HOOK_CMD is the capture script: per detection it appends the payload
  # to loop-events.jsonl beside the session and snapshots the session file before
  # the recovery rewrite — the evidence a degenerated run folder must hold.
  # `writeTextDir` (not `writeText`): a store-root file carries the hash prefix in
  # its basename, and `install <path> <dir>/` would copy it as
  # `<hash>-loop-police.json`, which loop-police never reads.
  loopPoliceConfig = pkgs.writeTextDir "loop-police.json" (builtins.toJSON {
    HOOK_CMD = "${piLoopCapture}/bin/pi-loop-capture";
  });

  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common
    # The renderer both homes share: it splices the sops key into the public catalog.
    ./modules/catalog/default.nix
    ./modules/pi-coding-agent/default.nix
    ./modules/pi-runner/default.nix
    ./modules/coreapi/default.nix
  ];

  # The age key that unlocks `secrets/pi-agent.yaml`, placed by hand on the host. Required: without
  # it the switch stops in activation, so the module asserts it at evaluation instead.
  sops.age.keyFile = "/var/lib/sops/age/keys.txt";

  # Both tokens used to be 0400 files written by hand (`/var/lib/coreapi/token` and
  # `/var/lib/pi-land/token`); they live here now, so a rotation is a `sops set` and a switch.
  # `coreapi` reads its copy as a systemd credential; `pi-land` keeps its default path, which is
  # where `cmd/pi-land`'s `-token-file` already points, so no caller changed.
  sops.secrets.coreapi-token = {
    key = "coreapi-token";
    sopsFile = ./secrets/pi-agent.yaml;
    mode = "0400";
  };
  sops.secrets.pi-land-token = {
    key = "pi-land-token";
    sopsFile = ./secrets/pi-agent.yaml;
    path = "/var/lib/pi-land/token";
    owner = "pi-land";
    group = "pi-land";
    mode = "0400";
  };

  piCodingAgent = {
    enable = true;
    # Both files are public and carry no key: they are edited whenever a model or a setting changes,
    # and `pi-catalog` splices in the one secret at boot. There is no plaintext alternative to turn
    # on — the key lives in `secrets/pi-agent.yaml` and nowhere else.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.json;
    extensions = [
      "${piLoopPolice}/extensions/loop-police.ts"
      "${loopPoliceConfig}/loop-police.json"
    ];
  };

  # The run host's own contract: the uid the cage runs as, its directories, the harness copy, the
  # netfilter fence keyed on that uid, and the launcher. `pi-run` and `pi-cage` are in place; `piapi`
  # waits on gate A2's rung.
  piRunner = {
    enable = true;
    harnessSource = aiTestsHarness;
    harnessRev = aiTestsRev;
    # The same catalog, and its own settings: a run has no use for the interactive extensions, and
    # the `packages` list would send `pi` to npm from a uid the fence holds to the gateway alone.
    # The catalog's key is spliced in by the seed, so a run does not depend on another home either.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.run.json;
    gateway = "192.168.18.32";
    extensions = [
      "${piLoopPolice}/extensions/loop-police.ts"
      "${loopPoliceConfig}/loop-police.json"
      "${piWriteGuard}/extensions/write-guard.js"
    ];
  };

  # The run API on 8097, reachable only from n8n (192.168.18.22): `cmd/coreapi`
  # from the ai-tests pin, exec'ing `pi-run` through a scoped sudo rule. Its
  # catalogue is the catalog's own model ids — the set a run can actually name.
  coreapi = {
    enable = true;
    package = coreapiPkg;
    catalogPath = ./config/models.json;
  };

  # pi-land: the only actor allowed to push a factory phase. No service and no
  # port — the factory connects as `n8n` under the sudo rules below.
  # It sits in systemPackages because
  # sudo's secure_path never looks at a user profile: a `pi-land` there would be
  # unresolvable exactly where n8n needs it. Its own user so the Forgejo token at
  # /var/lib/pi-land/token (0400, the sops secret `pi-land-token`, repository
  # write for issues and pull requests only) is readable by nothing else; group pi-runner is the
  # write access to the task's work/ and clone under /var/lib/pi-agent, which
  # pi-runner owns 0770 — the same shape coreapi uses for the slug gate.
  # `git` belongs here for the same reason `pi-land` does: the landing step shells out to it, and
  # `sudo pi-land` gets sudo's `secure_path`, which never looks at a user profile — the login
  # user's `git` is invisible to it. Measured 2026-12-09: `prep` died on `git: command not found`
  # before it could clone, while the same binary works once git is on the PATH.
  environment.systemPackages = [piLandPkg pkgs.git];
  users.groups.pi-land = {};
  users.users.pi-land = {
    isSystemUser = true;
    group = "pi-land";
    home = "/var/lib/pi-land";
    shell = "/run/current-system/sw/bin/nologin";
    extraGroups = [ "pi-runner" ];
  };

  # The uids that are fenced beside the run user, each with the whole of its egress. `coreapi` calls
  # llama-swap's `/running` for the occupancy gate and nothing else; `pi-land` clones and pushes to
  # Forgejo and nothing else. Addresses from `INFRA.md`; a wrong one fails `pi-fence`, and `coreapi`
  # refuses to start without it rather than run a blind gate.
  piRunner.extraFences = [
    {
      name = "coreapi";
      user = "coreapi";
      allow = ["192.168.18.11:8080"];
    }
    {
      name = "pi-land";
      user = "pi-land";
      allow = ["192.168.18.31:3000"];
    }
  ];

  systemd.tmpfiles.rules = [
    # Only the directory: the token at /var/lib/pi-land/token is the sops secret
    # `pi-land-token`, installed with owner pi-land and mode 0400.
    "d /var/lib/pi-land 0750 pi-land pi-land -"
  ];

  # n8n's own login. The door used to arrive as `nixos-pi-agent`, a `wheel` user with NOPASSWD on
  # everything: a compromised n8n — an unauthenticated webhook on the LAN, a container of a few
  # hundred megabytes — was root here, with no cage and no fence. The key is the same one n8n
  # already holds; only the account it opens changes. Root is used only to prep a task clone;
  # every Forgejo and label operation runs as `pi-land` and authenticates inside `pi-land`.
  users.users.n8n = {
    isNormalUser = true;
    home = "/var/lib/n8n";
    createHome = true;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDVA4Ut9sg9/Q78Ki4aQSwtvtF7wmizHkkdRLCGCXQIz n8n factory DEC 2026"
    ];
  };

  security.sudo.extraRules = [
    {
      users = ["n8n"];
      runAs = "root";
      commands = [
        {
          # Only prep runs as root; arguments are matched so no other verb can be reached.
          command = "/run/current-system/sw/bin/pi-land prep *";
          options = ["NOPASSWD"];
        }
      ];
    }
    {
      users = ["n8n"];
      runAs = "pi-land";
      commands = [
        {
          command = "/run/current-system/sw/bin/pi-land";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];

  users.users.nixos-pi-agent = {
    isNormalUser = true;

    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.nixosN8nSep2026
      # The factory's key is not here: it opens `n8n`, its own account. This one is `wheel`, and a
      # key that lands on a `wheel` account is root over SSH for whoever holds n8n's database.
      # The dev host's key. Without it the run host can only be reached from n8n, so the first
      # measurement of gate A (a `pi --version` from here) is refused.
      sshKeys.pablo
      sshKeys.deployRunner
    ];

    packages = basePackages {
      inherit pkgs;
      extra = with pkgs; [
        bat
        # `run.sh` refuses to start without node (`command -v node`), and `flock` is what makes its
        # one-run-at-a-time lock real instead of silently skipped.
        nodejs
        util-linux
        # `GUARD=1` is `battery/bin/pi-guard`, and that is `bwrap`. Without it here every run is
        # GUARD=0, which names the folder `__U` and cannot be a baseline.
        bubblewrap
      ];
    };
  };

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
  };

  # 6.7: a credential must not sit in a log. Once a day, the last 24 h of journald and the run
  # consoles are scanned for the shapes a token has. A hit fails the unit, which is where an
  # operator already looks (`systemctl --failed`), and the report names the source and the line,
  # never the value. Credentials only: the transcript of a run IS the product, so PII is out of
  # scope by design, not by oversight.
  systemd.services.audit-logs = {
    description = "Scan the last day of logs for credential shapes";
    path = [pkgs.coreutils pkgs.findutils pkgs.gnugrep];
    script = ''
      ${pkgs.systemd}/bin/journalctl --since "-24 h" -o cat |
        ${pkgs.bash}/bin/bash ${../../scripts/audit-logs.sh} /var/lib/pi-agent/runs /var/lib/coreapi/runs
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };
  };

  systemd.timers.audit-logs = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
    };
  };

  nix.settings.trusted-users = ["nixos-pi-agent"];

  system.stateVersion = "26.05";
}
