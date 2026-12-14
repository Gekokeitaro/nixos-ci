# The API n8n calls: it starts the same instruments the manual path does, one at a time, and holds
# the same lock. Only the ROCm host serves, so only it runs the service.
{
  config,
  lib,
  pkgs,
  isLlamacppRocm ? false,
  hostName,
  ...
}: let
  # The port benchapi answers on. n8n is the only caller, and the ExecStart and the iptables rule
  # below both name it through this one binding.
  benchapiPort = 8098;

  # From the same pin as the scripts it starts.
  benchapi = import ../packages/benchapi {
    inherit pkgs;
    llamaBenchRunner = config.benchRunner.pin;
  };
in {
  # The API's store: one folder per run, and the token beside it. The token file itself is
  # created by hand, 0400, because a secret has no business in this repository (TASKS.md).
  systemd.tmpfiles.rules = [
    "d /var/lib/benchapi 0750 ${hostName} users -"
    "d /var/lib/benchapi/runs 0750 ${hostName} users -"
  ];

  systemd.services.benchapi = lib.mkIf isLlamacppRocm {
    description = "benchapi: the HTTP surface that starts one instrument run at a time";
    wantedBy = [ "multi-user.target" ];
    after = [ "llama-swap.service" ];
    wants = [ "llama-swap.service" ];
    # A unit gets a PATH of its own, so the tools the scripts call are named here instead of
    # inherited: the argv a run execs must not depend on which profile the login shell had. `path`
    # is a service option, not a systemd setting, so it lives next to serviceConfig.
    path =
      [ config.benchRunner.scripts ]
      ++ (with pkgs; [
        bash
        coreutils
        curl
        findutils
        gawk
        gnugrep
        gnused
        jq
        procps
        systemd
        util-linux
      ]);
    serviceConfig = {
      # The same user that runs the instruments by hand: it owns the scripts' home, the GPU
      # groups and the lock's read access, and a separate user would need all three again.
      User = hostName;
      Group = "users";
      ExecStart = lib.concatStringsSep " " [
        "${benchapi}/bin/benchapi"
        "-addr 0.0.0.0:${toString benchapiPort}"
        "-bin ${config.benchRunner.scripts}/bin"
      ];
      # Copied to $CREDENTIALS_DIRECTORY/benchapi-token, 0400, for the life of the unit: the token
      # is never an argument (which `ps` shows) nor a line in this file. The source is the sops
      # secret the host's configuration declares (ROCm only), not a hand-written file.
      LoadCredential = ["benchapi-token:${config.sops.secrets.benchapi_token.path}"];
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  # n8n is the only caller: the port answers one address, not the LAN. `extraCommands` because the
  # active backend here is iptables (`networking.nftables.enable` defaults to false), and this
  # module runs it just before the final refuse rule. `extraInputRules` would be worse than
  # useless: it is declared by the nftables backend and silently ignored by this one, so the rule
  # would evaluate and then not exist. If the host ever moves to nftables this fails the build
  # with "extraCommands is incompatible with the nftables based firewall" instead.
  networking.firewall.extraCommands = lib.mkIf isLlamacppRocm ''
    iptables -A nixos-fw -p tcp -s 192.168.18.22 --dport ${toString benchapiPort} -j nixos-fw-accept
  '';
}
