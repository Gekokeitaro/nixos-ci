{
  pkgs,
  ...
}: let
  # The harness the run host executes: `battery/` from this revision, seeded at boot. Pinned the way
  # `llamaBenchRunner` is — revision plus hash — because a fixed-output derivation needs no network
  # on a rebuild and two machines that build it get one store path. A revision rather than a branch,
  # because a run's `meta.json` quotes the harness it ran, and a branch would make two runs of one
  # battery incomparable.
  aiTests = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/ai-tasks-tests.git";
    rev = "96e435f72b3c5b7e760d173e0962fb4009faca7f";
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
    ./modules/pi-coding-agent/default.nix
    ./modules/pi-runner/default.nix
  ];

  piCodingAgent = {
    enable = true;
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.json;
    extensions = [];
    # sops is wired and off (the option's default): the OmniRoute key is plaintext in
    # `config/models.json` until the age key and `secrets/pi-agent.yaml` exist. Flipping
    # `useSops` is then the whole change — `modules/pi-coding-agent` renders that path.
  };

  # The run host's own contract: the uid the cage runs as, its directories, the harness copy and
  # the network fence. `pi-cage` and `pi-run` land on top of it after gate A2 picks the rung.
  piRunner = {
    enable = true;
    harnessSource = aiTests;
    # The same catalog and settings the login user reads: `pi-runner` gets its own copy at boot,
    # because a run must not depend on another user's home to find a provider.
    modelsPath = ./config/models.json;
    settingsPath = ./config/settings.json;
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
