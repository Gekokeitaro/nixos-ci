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
    # The role the backup timer on nixos-ci logs in as: read-only over the data, plus CREATEDB so the
    # weekly restore check can put a dump into a scratch database. It owns nothing.
    secrets.backup_db_password = {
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
      host  n8n      n8n    10.10.0.22/32 scram-sha-256
      # Keep the LAN path for rollback during #76.
      host  n8n      n8n    192.168.18.22/32 scram-sha-256
      host  hindsight hindsight 192.168.18.19/32 scram-sha-256
      # The backup puller on nixos-ci: dumps only, never a write.
      host  all   backup    192.168.18.10/32 scram-sha-256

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
      PSQL=${config.services.postgresql.package}/bin/psql
      PASS_N8N=$(cat ${config.sops.secrets.n8n_db_password.path})
      PASS_HS=$(cat ${config.sops.secrets.hindsight_db_password.path})
      PASS_BACKUP=$(cat ${config.sops.secrets.backup_db_password.path})
      if ! $PSQL -U postgres -tAc "SELECT 1 FROM pg_roles WHERE rolname='backup'" | grep -q 1; then
        $PSQL -U postgres -c "CREATE ROLE backup LOGIN"
      fi
      $PSQL -U postgres <<SQL
      ALTER ROLE backup WITH LOGIN PASSWORD '$PASS_BACKUP';
      GRANT pg_read_all_data TO backup;
      ALTER ROLE backup CREATEDB;
      ALTER ROLE n8n WITH PASSWORD '$PASS_N8N';
      ALTER ROLE hindsight WITH PASSWORD '$PASS_HS';
      SQL
      $PSQL -d hindsight -c "CREATE EXTENSION IF NOT EXISTS vector;"
      # And in `template1`, once: a scratch database created for the weekly restore inherits it,
      # so restoring a dump whose tables carry a `vector` column does not need a superuser. The
      # restore check then proves the data, which is the point, instead of proving pgvector can
      # be installed a second time.
      $PSQL -d template1 -c "CREATE EXTENSION IF NOT EXISTS vector;" \
        -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
    '';
  };
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -i eth1 -s 10.10.0.22 -d 10.10.0.91 -p tcp --dport 5432 -j nixos-fw-accept
    iptables -A nixos-fw -i eth0 -s 192.168.18.22 -d 192.168.18.91 -p tcp --dport 5432 -j nixos-fw-accept
    iptables -A nixos-fw -i eth0 -s 192.168.18.19 -d 192.168.18.91 -p tcp --dport 5432 -j nixos-fw-accept
    iptables -A nixos-fw -i eth0 -s 192.168.18.10 -d 192.168.18.91 -p tcp --dport 5432 -j nixos-fw-accept
  '';

  nix.settings.trusted-users = ["nixos-postgresql"];

  system.stateVersion = "26.05";
}
