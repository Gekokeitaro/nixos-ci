{
  pkgs,
  ...
}: let
  # The harness the run host executes: `battery/` from this revision, seeded at boot. Pinned the way
  # `llamaBenchRunner` is — revision plus hash — because a fixed-output derivation needs no network
  # on a rebuild and two machines that build it get one store path. A revision rather than a branch,
  # because a run's `meta.json` quotes the harness it ran, and a branch would make two runs of one
  # battery incomparable.
  # Named once: `fetchgit` needs it, and so does `pi-run`, which records it in a run's `meta.json`
  # — the seeded tree has no `.git`, so `git rev-parse` there would answer `unknown`.
  aiTestsRev = "96e435f72b3c5b7e760d173e0962fb4009faca7f";
  aiTests = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/ai-tasks-tests.git";
    rev = aiTestsRev;
    # No submodules, which is what `nix-prefetch-git` assumes when it hashes the checkout.
    fetchSubmodules = false;
    # Not known from here: computing it needs `nix`. `fakeHash` makes the build fail with the real
    # value in the mismatch error; `nix-prefetch-git` prints the same value without building. Both
    # commands are in this host's AGENTS.md.
    #hash = pkgs.lib.fakeHash;
    hash = "sha256-g65uMU6nIdcZ/QraOfc9Npyr1Va3f4ZVa54IMLXhEqY=";
  };
in {
  imports = [
    ../../common
    # The renderer both homes share: it splices the sops key into the public catalog.
    ./modules/catalog/default.nix
    ./modules/pi-coding-agent/default.nix
    ./modules/pi-runner/default.nix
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
  # the network fence. `pi-cage` and `pi-run` land on top of it after gate A2 picks the rung.
  piRunner = {
    enable = true;
    harnessSource = aiTests;
    harnessRev = aiTestsRev;
    # The same catalog, and its own settings: a run has no use for the interactive extensions, and
    # the `packages` list would send `pi` to npm from inside a fence that only allows the gateway.
    # The catalog's key is spliced in by the seed, so a run does not depend on another home either.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.run.json;
    gateway = "192.168.18.28";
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
