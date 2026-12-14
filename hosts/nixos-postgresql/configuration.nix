{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common
  ];

  sops = {
    age.keyFile = "/home/nixos-postgresql/.config/sops/age/keys.txt";
    secrets.n8n_db_password = {
      sopsFile = ../../common/secrets/postgresql-shared.yaml;
      mode = "0444";
    };
    secrets.hindsight_db_password = {
      sopsFile = ../../common/secrets/postgresql-shared.yaml;
      mode = "0444";
    };
  };

  users.users.nixos-postgresql = {
    isNormalUser = true;

    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      # The dev host's key: the database is the one host whose state the whole
      # workspace reasons about, and `pg_stat_activity` is read from here.
      sshKeys.pablo
      # The Forgejo runner's deploy key, so `.forgejo/workflows/deploy-postgresql.yml`
      # can reach the host. It works only after this file has been applied once by
      # hand: a key cannot deploy itself.
      sshKeys.deployRunner
    ];

    packages = basePackages {
      inherit pkgs;
      extra = [pkgs.bat];
    };
  };

  services.postgresql = {
    enable = true;
    enableTCPIP = true;

    ensureDatabases = ["n8n" "hindsight"];
    ensureUsers = [
      {
        name = "n8n";
        ensureDBOwnership = true;
      }
      {
        name = "hindsight";
        ensureDBOwnership = true;
      }
    ];

    authentication = pkgs.lib.mkOverride 10 ''
      #type database DBuser origin-address auth-method
      # `peer`, not `trust`: a local connection must be the OS user of the role it claims, so
      # nothing else on this host can connect as `postgres`. Everything local runs as the postgres
      # user (`one-shot-config`, the maintenance recipes). The network rules are scoped by address.
      local all      all    peer
      host  n8n      n8n    192.168.18.22/24 scram-sha-256
      host  hindsight hindsight 192.168.18.19/24 scram-sha-256

    '';

    extensions = postgresPackages: with postgresPackages; [pgvector];
  };

  systemd.services.one-shot-config = {
    description = "Sets the n8n role password from the sops secret";
    after = ["postgresql.service"];
    wants = ["postgresql.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig.Type = "oneshot";
    serviceConfig.User = "postgres";
    script = ''
      PASS_N8N=$(cat ${config.sops.secrets.n8n_db_password.path})
      PASS_HS=$(cat ${config.sops.secrets.hindsight_db_password.path})
      ${config.services.postgresql.package}/bin/psql -U postgres <<SQL
      ALTER ROLE n8n WITH PASSWORD '$PASS_N8N';
      ALTER ROLE hindsight WITH PASSWORD '$PASS_HS';
      SQL
      ${config.services.postgresql.package}/bin/psql -d hindsight -c "CREATE EXTENSION IF NOT EXISTS vector;"
    '';
  };
  networking.firewall.allowedTCPPorts = [5432];

  nix.settings.trusted-users = ["nixos-postgresql"];

  system.stateVersion = "26.05";
}
