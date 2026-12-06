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
  # `a6b8135` carries a real fetchgit SRI (filled 2026-12-06) and the host fetched and seeded it
  # on `system-19-link`; `packages/ai-tests-harness`'s `pnpmDeps` hash is real too. The pin still
  # has to stay fetchable — a revision GitLab does not have fails the fetch on rebuild.
  # `nix-prefetch-git` (command in this host's AGENTS.md) prints the SRI for the next bump.
  # Paste rev and hash together; never one of them.
  aiTestsRev = "a6b8135f79e790dbe1ddc9a5498988c695a8299f";
  aiTests = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/ai-tasks-tests.git";
    rev = aiTestsRev;
    # No submodules, which is what `nix-prefetch-git` assumes when it hashes the checkout.
    fetchSubmodules = false;
    hash = "sha256-Q/fZU+KepARlq29rnHcSsiQ4TBTHdUznXz728WhdLig=";
  };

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

  piCodingAgent = {
    enable = true;
    # Both files are public and carry no key: they are edited whenever a model or a setting changes,
    # and `pi-catalog` splices in the one secret at boot. There is no plaintext alternative to turn
    # on — the key lives in `secrets/pi-agent.yaml` and nowhere else.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.json;
  };

  # The run host's own contract: the uid the cage runs as, its directories, the harness copy and
  # the network fence. `pi-run` and `pi-cage` are in place; `piapi` waits on gate A2's rung.
  piRunner = {
    enable = true;
    harnessSource = aiTestsHarness;
    harnessRev = aiTestsRev;
    # The same catalog, and its own settings: a run has no use for the interactive extensions, and
    # the `packages` list would send `pi` to npm from inside a fence that only allows the gateway.
    # The catalog's key is spliced in by the seed, so a run does not depend on another home either.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.run.json;
    gateway = "192.168.18.28";
  };

  # The run API on 8097, reachable only from n8n (192.168.18.22): `cmd/coreapi`
  # from the ai-tests pin, exec'ing `pi-run` through a scoped sudo rule. Its
  # catalogue is the catalog's own model ids — the set a run can actually name.
  coreapi = {
    enable = true;
    package = coreapiPkg;
    catalogPath = ./config/models.json;
  };

  users.users.nixos-pi-agent = {
    isNormalUser = true;

    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGApUnvphJshC3LJ4QxDu8fm3JqEnSWZ6ewhf6gQuF7V PopOS OCT 2024"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFeASXjLf7TjNTxO5CZ4Aa6z8hyFG0CXAe4FhcpZOEp6 NixOS-CI MAY 2026"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJlIVU/DVCYrcuFm/DrU85FYrh1ZsDR0wc+AXsDwPreV nixos-n8n SEP 2026"
      # The dev host's key. Without it the run host can only be reached from n8n, so the first
      # measurement of gate A (a `pi --version` from here) is refused.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOItHReLpLr0DZHohVHBdqu7CePpsuQ3ANa0UsUX0xj+ pablo.bugarin.camara@gmail.com"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG1kMUYO4VHcsypjXFxKcmdzki6/L0dcIW2BW2eopotS deploy-runner"
    ];

    packages = with pkgs; [
      tree
      git
      curl
      wget
      bat
      magic-wormhole
      # `run.sh` refuses to start without node (`command -v node`), and `flock` is what makes its
      # one-run-at-a-time lock real instead of silently skipped.
      nodejs
      util-linux
      # `GUARD=1` is `battery/bin/pi-guard`, and that is `bwrap`. Without it here every run is
      # GUARD=0, which names the folder `__U` and cannot be a baseline.
      bubblewrap
    ];
  };

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
  };

  nix.settings.trusted-users = ["nixos-pi-agent"];

  nix.settings.experimental-features = ["nix-command" "flakes"];

  system.stateVersion = "26.05";
}
