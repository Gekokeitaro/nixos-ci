{
  pkgs,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common
    ./modules/forgejo-runner.nix
  ];

  sops = {
    defaultSopsFile = ./secrets.yaml;
    age.keyFile = "/home/nixos-ci/.config/sops/age/keys.txt";
    secrets.forgejo-runner-token = {};
  };

  # Backups live here, not on the database host: two LXCs, two disks, and this one is awake anyway.
  # The puller logs in as the `backup` role — read-only over the data plus CREATEDB for the check —
  # and the role's password is the same sops secret the database host sets it from.
  sops.secrets.backup_db_password = {
    sopsFile = ../../common/secrets/postgresql-shared.yaml;
    mode = "0400";
  };

  systemd.services.backup-db = {
    description = "Dump the n8n and hindsight databases";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [pkgs.postgresql pkgs.coreutils pkgs.bash];
    script = ''
      set -euo pipefail
      out=/var/backups/postgres
      install -d -m 0750 "$out"
      stamp=$(date -u +%F)
      export PGPASSWORD="$(cat /run/secrets/backup_db_password)"
      for db in n8n hindsight; do
        ${pkgs.postgresql}/bin/pg_dump -h 192.168.18.91 -U backup -Fc -d "$db" -f "$out/$db-$stamp.dump"
        echo "backup-db: $db $(stat -c %s "$out/$db-$stamp.dump") bytes"
      done
      bash ${../../scripts/prune-backups.sh} "$out" 6 '*.dump'
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };
  };

  systemd.timers.backup-db = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "02:30";
      Persistent = true;
    };
  };

  # The restore is the part everyone skips. Weekly: put the newest dump into a scratch database,
  # compare the number of tables with the source, and drop it. A failure here is a failed unit, which
  # is where an operator already looks.
  systemd.services.restore-check = {
    description = "Restore the newest dump into a scratch database and compare it";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [pkgs.postgresql pkgs.coreutils pkgs.bash];
    script = ''
      set -euo pipefail
      export PGPASSWORD="$(cat /run/secrets/backup_db_password)"
      PSQL=${pkgs.postgresql}/bin/psql
      tables() { $PSQL -h 192.168.18.91 -U backup -d "$1" -tAc "select count(*) from information_schema.tables where table_schema='public'"; }
      for db in n8n hindsight; do
        dump=$(ls -1 /var/backups/postgres/$db-*.dump | sort | tail -1)
        toc=$(mktemp)
        scratch="restorecheck_$db"
        $PSQL -h 192.168.18.91 -U backup -d postgres -c "DROP DATABASE IF EXISTS $scratch" >/dev/null
        $PSQL -h 192.168.18.91 -U backup -d postgres -c "CREATE DATABASE $scratch" >/dev/null
        # `--no-owner --no-privileges`: the dump carries OWNER TO n8n, and the backup role must not
        # become n8n to restore a copy of it. Ownership is not what this check proves.
        # The extension lines go too: `vector` is installed in `template1` and owned by postgres, so
        # the scratch database already has it and a COMMENT ON EXTENSION would need its owner.
        ${pkgs.postgresql}/bin/pg_restore -l "$dump" | grep -v 'EXTENSION' > "$toc"
        ${pkgs.postgresql}/bin/pg_restore --no-owner --no-privileges --exit-on-error \
          -L "$toc" -h 192.168.18.91 -U backup -d "$scratch" "$dump"
        got=$(tables "$scratch")
        want=$(tables "$db")
        echo "restore-check: $db restored $got tables, source has $want, from $dump"
        if [ "$got" != "$want" ]; then
          echo "restore-check: $db restored $got tables but the source has $want" >&2
          exit 1
        fi
        $PSQL -h 192.168.18.91 -U backup -d postgres -c "DROP DATABASE $scratch" >/dev/null
      done
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };
  };

  systemd.timers.restore-check = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "Sun 03:30";
      Persistent = true;
    };
  };

  # Forgejo keeps the issues and labels — the workspace's state — in one SQLite file. It is copied
  # with SQLite's own online backup (`.backup`), which is safe while the server writes, and pulled
  # here with the runner's deploy key; the temporary file on the Forgejo host is removed after.
  systemd.services.backup-forgejo = {
    description = "Copy the Forgejo database here";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [pkgs.openssh pkgs.coreutils pkgs.bash];
    script = ''
      set -euo pipefail
      key=/run/credentials/forgejo-runner-ci.service/deploykey
      out=/var/backups/forgejo
      install -d -m 0750 "$out"
      stamp=$(date -u +%F)
      opts="-i $key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/var/lib/backup-ssh/known_hosts"
      install -d -m 0700 /var/lib/backup-ssh
      ssh $opts nixos-forgejo@192.168.18.31 'sudo -n sqlite3 /var/lib/forgejo/data/forgejo.db ".backup /tmp/forgejo-backup.db"'
      scp $opts nixos-forgejo@192.168.18.31:/tmp/forgejo-backup.db "$out/forgejo-$stamp.db"
      ssh $opts nixos-forgejo@192.168.18.31 'sudo -n rm -f /tmp/forgejo-backup.db'
      echo "backup-forgejo: $(stat -c %s "$out/forgejo-$stamp.db") bytes"
      bash ${../../scripts/prune-backups.sh} "$out" 6 '*.db'
    '';
    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };
  };

  systemd.timers.backup-forgejo = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "02:45";
      Persistent = true;
    };
  };

  users.users.nixos-ci = {
    isNormalUser = true;

    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.ibuki
      sshKeys.pablo
      sshKeys.deployRunner
    ];

    packages = basePackages {
      inherit pkgs;
      extra = [pkgs.bat];
    };
  };

  programs.ssh.extraConfig = ''
    Host nixos-llamaswap-rocm
    HostName 192.168.18.11
  '';

  system.stateVersion = "26.05";
}
