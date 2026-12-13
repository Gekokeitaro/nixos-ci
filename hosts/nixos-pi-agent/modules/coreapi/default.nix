# coreapi: the HTTP surface n8n calls to start one battery run on this host — the
# benchapi shape (202 + poll + log, bearer in a credential, one run at a time,
# firewall to 192.168.18.22 only) over ai-tests' `cmd/coreapi`, on port 8097 by
# default (`coreapi.port`).
#
# Its plans exec `pi-run`, which is why the unit needs a `pi-run` of its own on
# PATH: the plan's argv[0] is the bare name, and pi-run's launcher half refuses
# to start a run as a non-root user outside pi-runner.slice. The wrapper below is
# the sudo hop, and the sudoers rule names that one command — never NOPASSWD: ALL.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.coreapi;
  root = "/var/lib/coreapi";
  # The deployed path is stable across generations, which is what makes it a
  # usable sudoers command; the wrapper invokes exactly this string and the
  # sudoers entry below names the same one.
  piRun = "/run/current-system/sw/bin/pi-run";
  # The unit reads its bearer here, and sops installs the secret here. One literal, so no
  # tree can point the credential at a hand-written file the migration deleted (2026-12-13).
  credentialPath = "/run/secrets/coreapi-token";

  # coreapi's plans name `pi-run` and nothing else, resolved on the unit's PATH.
  # This wrapper is the only thing that turns that into root: `sudo -n` on the
  # deployed pi-run, which the launcher half then re-execs inside pi-runner.slice
  # as pi-runner. It is deliberately not a systemPackage — a `pi-run` there would
  # collide with the real one in /run/current-system/sw/bin.
  piRunSudo = pkgs.writeShellScriptBin "pi-run" ''
    exec /run/wrappers/bin/sudo -n ${piRun} "$@"
  '';

  # The catalogue coreapi refuses unknown client ids against, rendered from the
  # same catalog the run user is seeded with: the model ids of config/models.json,
  # one per line — the set pi-run re-checks on the host before it takes the lock.
  # The remote fetch of what OmniRoute's /v1/models actually serves is a later
  # task; until then this file is the served set the host can run.
  catalog = pkgs.writeText "coreapi-catalog" (
    pkgs.lib.concatStringsSep "\n"
      (map (m: m.id) (builtins.fromJSON (builtins.readFile cfg.catalogPath)).providers."llama-swap".models)
    + "\n"
  );
in {
  options.coreapi = {
    enable = lib.mkEnableOption "the coreapi run API";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8097;
      description = ''
        The port coreapi answers on. n8n is the only caller, and the firewall
        rule below opens it to that address alone.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      description = ''
        The `buildGoModule` output of ai-tests' `cmd/coreapi`, built from the same
        `fetchgit` pin as the harness (`packages/coreapi`).
      '';
    };

    catalogPath = lib.mkOption {
      type = lib.types.path;
      description = ''
        The pi catalog (`config/models.json`): its `llama-swap` model ids become the
        `-catalog-file` coreapi checks client ids against at startup.
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    # A path systemd resolves at start cannot be checked by building, and NixOS `assertions`
    # are only read at activation: a tree whose credential points at a file nobody writes still
    # builds and still copies, and the host is left serving nothing (2026-12-13: 243/CREDENTIALS
    # in a loop after the sops migration deleted the 0400 file). A `throw` is what fails the
    # evaluation, which is the only place early enough to matter.
    if !(config.sops.secrets ? coreapi-token)
    then throw "coreapi: the sops secret `coreapi-token` is not declared; the unit reads ${credentialPath}"
    else {
      users.groups.coreapi = {};
    users.users.coreapi = {
      isSystemUser = true;
      group = "coreapi";
      home = root;
      shell = "/run/current-system/sw/bin/nologin";
      # The slug gate renames a finished runs/<slug> aside inside
      # /var/lib/pi-agent/runs, which pi-runner owns 0770: group membership is the
      # write access, not a second owner. The lock file it probes is 0644, so the
      # read needs no group at all.
      extraGroups = [ "pi-runner" ];
    };

    # One command, as root, without a password: pi-run's launcher half. No
    # NOPASSWD: ALL — the wheel rule in common/config does not reach this user
    # because it is not in wheel.
    security.sudo.extraRules = [
      {
        users = [ "coreapi" ];
        runAs = "root";
        commands = [
          {
            command = piRun;
            options = [ "NOPASSWD" ];
          }
          # A cancel must stop the transient unit it created: killing the
          # systemd-run client leaves pi-run running inside it (measured
          # 2026-12-10). The unit name is the glob's suffix, never a bare
          # systemctl; the code calls these two paths exactly.
          {
            command = "/run/current-system/sw/bin/systemctl stop pi-run-*";
            options = [ "NOPASSWD" ];
          }
          {
            command = "/run/current-system/sw/bin/systemctl stop pi-task-*";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];

    systemd.tmpfiles.rules = [
      "d ${root} 0750 coreapi coreapi -"
      "d ${root}/runs 0750 coreapi coreapi -"
      # The token is the sops secret `coreapi-token` (configuration.nix), loaded as a credential;
      # only the directory belongs to this module.
    ];

    systemd.services.coreapi = {
      description = "coreapi: the HTTP surface n8n calls to start one battery run";
      wantedBy = [ "multi-user.target" ];
      # A run needs the seeded harness and the run root; pi-run refuses loudly
      # without them, but ordering costs nothing. `pi-fence` is required, not only
      # ordered: this process parses untrusted HTTP and its occupancy gate is only
      # worth something while its own chain allows llama-swap and closes the rest —
      # a fence that failed to install must keep the API down instead of leaving a
      # blind gate serving 202s.
      wants = [ "pi-seed.service" ];
      requires = [ "pi-fence.service" ];
      after = [ "pi-seed.service" "pi-fence.service" ];
      # argv[0] of every plan is `pi-run`, resolved here: the wrapper first, then
      # the tools pi-run's launcher half calls under sudo's preserved PATH (sudo
      # keeps the caller's PATH through env_check; the run half sets its own).
      path = [
        piRunSudo
        pkgs.coreutils
        pkgs.gnugrep
      ];
      serviceConfig = {
        User = "coreapi";
        Group = "coreapi";
        # Everything else is the binary's default and already right: -runs
        # /var/lib/coreapi/runs, -battery-runs /var/lib/pi-agent/runs,
        # -lock /run/pi-agent/run.lock, -llamaswap-url http://192.168.18.11:8080.
        # -benchapi-url stays empty: whether 8098 opens to this host is an open
        # decision (ai-tests TASKS.md), and the gate skips the signal without it.
        # -token-file resolves $CREDENTIALS_DIRECTORY/coreapi-token, the name
        # cmd/coreapi reads, so LoadCredential's name must stay coreapi-token.
        # The source is the sops secret (0400, root), not a hand-written file.
        ExecStart = lib.concatStringsSep " " [
          "${cfg.package}/bin/coreapi"
          "-addr 0.0.0.0:${toString cfg.port}"
          "-catalog-file ${catalog}"
        ];
        LoadCredential = ["coreapi-token:${credentialPath}"];
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    # n8n is the only caller: the port answers one address, not the LAN. Same
    # shape as benchapi's 8098 rule on llamaswap-lxc — iptables, because the
    # active backend is iptables (networking.nftables.enable defaults to false);
    # extraInputRules would be silently ignored by it and fail the build loudly
    # if the host ever moves to nftables.
    networking.firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp -s 192.168.18.22 --dport ${toString cfg.port} -j nixos-fw-accept
    '';
    }
  );
}
