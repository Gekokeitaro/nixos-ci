# llama-bench-runner on this host: the pinned source tree, its scripts packaged into bin/, and the
# lock every instrument takes. The pin is declared once here and read back as an option, because
# benchapi is built from the same revision (modules/benchapi.nix) and the user's packages need the
# scripts; two files importing the pin separately is how the two drift apart.
{
  lib,
  pkgs,
  hostName,
  ...
}: let
  llamaBenchRunner = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/llama-bench-runner.git";
    rev = "d44a2b9bdab6661fac65d51fa6dcb8590141a650";
    # No submodules, which is what update-llama-bench-runner assumes when prefetching.
    fetchSubmodules = false;
    hash = "sha256-rKoH53UY1vQ6aXcEMgkZChun6waBXgFcRFThta6hWmU=";
  };

  # The repo's scripts, packaged in bin/ (read-only store).
  llamaBenchRunnerScripts = pkgs.runCommand "llama-bench-runner-scripts" {} ''
    mkdir -p $out/bin
    cp ${llamaBenchRunner}/scripts/*.sh $out/bin/
    chmod +x $out/bin/*
    patchShebangs $out/bin
  '';
in {
  options.benchRunner = {
    pin = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = ''
        The `llama-bench-runner` source tree this host's instruments and its API come from.
      '';
    };

    scripts = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = ''
        The same pin's `scripts/` packaged into `bin/`: the run path of every instrument, and
        benchapi's `-bin`.
      '';
    };
  };

  config = {
    benchRunner.pin = llamaBenchRunner;
    benchRunner.scripts = llamaBenchRunnerScripts;

    # One run at a time on this host. Every instrument takes this file's flock before it touches
    # the GPU (llama-bench-runner's scripts/run-lock.sh), and the API n8n will call takes the same
    # one: a process scan cannot close the window between the check and the exec, a lock can.
    # /run, because a reboot has to drop a stale holder with everything else. `f` creates it 0644
    # so every user that may run an instrument can take the lock without owning the file.
    # `mkBefore` keeps these two ahead of the API's store rules: module merge order is not the order
    # of the `imports` list, and the lock is what both the instruments and the API need first.
    systemd.tmpfiles.rules = lib.mkBefore [
      "d /run/llama-bench 0755 ${hostName} users -"
      "f /run/llama-bench/run.lock 0644 ${hostName} users -"
    ];
  };
}
