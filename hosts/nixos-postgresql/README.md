# nixos-postgresql

Central PostgreSQL server for `nixos-n8n` and `nixos-hindsight`. Includes
pgvector for vector similarity search (Hindsight).

## Build

```bash
nixos-rebuild build-image --image-variant lxc --flake .#nixos-postgresql
```

## Exposed ports

| Service | Address | Port |
|---|---|---|
| PostgreSQL | address in [INFRA.md](../../INFRA.md) | 5432 |

`enableTCPIP` enables the listener. Firewall rules restrict each path;
HBA restricts each SCRAM login to a single source per rule.

## Databases

| Database | Owner | Used by |
|---|---|---|
| `n8n` | `n8n` | `nixos-n8n` (private, LAN rollback) |
| `hindsight` | `hindsight` | `nixos-hindsight` (LAN) |

The `hindsight` DB also has the `pgvector` extension installed.

## Secrets

Managed by sops-nix, both sourced from
`common/secrets/postgresql-shared.yaml`:
- `n8n_db_password`
- `hindsight_db_password`

A `one-shot-config` systemd service reads these secrets and runs
`ALTER ROLE â€¦ WITH PASSWORD` on every boot to keep passwords in sync.

## First boot

1. Import the tarball, create and start the LXC.
2. The one-shot service sets the passwords for `n8n` and `hindsight` roles
   from sops secrets and installs `pgvector` on the `hindsight` DB.
3. Confirm: `sudo -u postgres psql -d n8n -c "\dt"` should connect without
   error.
4. Verify the client paths below before starting n8n and Hindsight.

## Private database pilot

1. Drain executions and pause dispatches. On each guest record `readlink -f
   /run/current-system` and `readlink /nix/var/nix/profiles/system`; require
   the active system to match the resolved profile. Before either dispatch,
   pin the running closure on **both** guests. Stop on failure. If already
   pinned, verify the direct target against the recorded path; never replace it.

   ```bash
   before=$(readlink -e /run/current-system) &&
     test "$before" = "$(readlink -e /nix/var/nix/profiles/system)" &&
     sudo ln -sT "$before" /nix/var/nix/gcroots/pilot76-before
   ```

   Check `sudo podman network inspect
   $(sudo podman network ls -q)` on n8n for overlap with the [pilot subnet](../../INFRA.md#private-database-pilot-76).
   Follow the [workspace runbook](../../../docs/runbooks/76-private-network.md)
   for interface setup. Require `ip -4 route get 10.10.0.91` on n8n and
   `ip -4 route get 10.10.0.22` on PostgreSQL to select `eth1` with the
   corresponding private source. Require `ip -4 route show default` on both
   to show only `eth0`. Stop on any mismatch.
2. In Forgejo Actions dispatch **deploy-postgresql.yml** on reviewed `main`.
   Both workflows are dispatch-only and switch via LAN. Wait for green.
   On PostgreSQL run `sudo iptables -S nixos-fw` and
   `sudo -u postgres psql -c 'SELECT * FROM pg_hba_file_rules WHERE error IS NOT NULL'`
   (zero rows). Require four scoped TCP grants and no global grant for 5432.
   From pi-agent, `timeout 5 bash -c 'echo >/dev/tcp/192.168.18.91/5432'`
   must fail. Record `sudo -u postgres psql -Atc 'SELECT clock_timestamp()'`
   after the switch. Open new LAN connections from both applications (recycle
   idle pools if necessary). Require a `backend_start` later than that timestamp
   for each client in the query below. On CI run `sudo systemctl start backup-db.service` and check
   `sudo journalctl -u backup-db.service -n 15` for both successful dumps.
3. From CT 202 authenticate through the running container before moving the client:

   ```bash
   sudo podman exec -i n8n node - <<'JS'
   const { Client } = require(require.resolve('pg', { paths: ['/usr/local/lib/node_modules/n8n'] }));
   const db = new Client({
     host: '10.10.0.91', port: 5432, database: 'n8n', user: 'n8n',
     password: require('node:fs').readFileSync(process.env.DB_POSTGRESDB_PASSWORD_FILE, 'utf8').trim(),
     connectionTimeoutMillis: 5000, query_timeout: 5000
   });
   db.connect()
     .then(() => db.query('SELECT current_user, current_database(), inet_client_addr(), inet_server_addr()'))
     .then(result => console.log(result.rows))
     .finally(() => db.end())
     .catch(error => { console.error(error.message); process.exitCode = 1; });
   JS
   ```

   Require exit 0 and `n8n`, `n8n`, `10.10.0.22`, `10.10.0.91` in order.
   Record a new PostgreSQL timestamp before dispatching **deploy-n8n.yml** at the same `main` SHA.
   Require green, `curl -fsS http://127.0.0.1:5678/healthz/readiness` on
   n8n and a successful workflow. On PostgreSQL repeat:

   ```bash
   sudo -u postgres psql -c "SELECT usename, client_addr, backend_start FROM pg_stat_activity WHERE usename IN ('n8n','hindsight')"
   ```

   Require n8n sessions only from its private address, started after the second
   timestamp, and Hindsight sessions only from its LAN address.
4. **Rollback:** stop dispatches. Restore CT 202 first if changed. Verify the
   pin matches that guest's recorded store path. Restore the profile directly
   even if the old generation has been deleted:

   ```bash
   before=$(readlink -e /nix/var/nix/gcroots/pilot76-before) &&
     test -x "$before/bin/switch-to-configuration" &&
     sudo nix-env -p /nix/var/nix/profiles/system --set "$before" &&
     sudo "$before/bin/switch-to-configuration" switch &&
     test "$(readlink -e /run/current-system)" = "$before" &&
     test "$(readlink -e /nix/var/nix/profiles/system)" = "$before"
   ```

   Check readiness and a fresh n8n LAN session. Keep the dual-path server
   unless it failed; if necessary restore CT 901 from its own pin and recheck
   both clients and backups. Skip guests whose profile and running system both match.
   Remove private interfaces only after LAN recovery. Reconcile `main` before
   resuming dispatches. After verified recovery or release of the rollback
   window, run `sudo unlink /nix/var/nix/gcroots/pilot76-before` on both guests.

## SSH

```bash
ssh nixos-postgresql@<IP>
```

## Collation after a glibc bump

Every database carries the collation version it was created with, and nixpkgs' glibc changes it
under the server. The symptom is a warning on **every** connection and text indexes still sorted by
the old rules:

```
WARNING: database "n8n" has a collation version mismatch
DETAIL: The database was created using collation version 2.42, but the operating system provides version 2.44.
```

`ALTER DATABASE ... REFRESH COLLATION VERSION` takes the new version, and `REINDEX DATABASE`
rebuilds the indexes with it. **The reindex must run connected to the database it names** — from a
session on `postgres` it answers `can only reindex the currently open database`. Measured
2026-12-14: `n8n` (45 MB, 315 indexes) 0 s, `hindsight` (303 MB) 3 s, both without a write lock
worth mentioning because `REINDEX DATABASE` on a small database is a second.

```bash
for db in n8n hindsight postgres template1; do
  sudo -u postgres psql -d "$db" -v ON_ERROR_STOP=1 \
    -c "ALTER DATABASE $db REFRESH COLLATION VERSION;" \
    -c "REINDEX DATABASE $db;"
done
```

Check what is left: `select datname, datcollversion from pg_database;` must agree with
`ldd --version | head -1`, and `select count(*) from pg_index where not indisvalid;` must be 0 on
each database. `template0` has no version and is left alone.
## Apply changes

Remote:

```bash
nixos-rebuild switch --flake .#nixos-postgresql --target-host <user>@<ip> --elevate=sudo
```

Inside the container:

```bash
sudo nixos-rebuild switch --flake .#nixos-postgresql
```

## Password rotation

1. Update the password in `common/secrets/postgresql-shared.yaml` with sops.
2. Re-apply `nixos-postgresql` (the one-shot service writes the new password).
3. Update the same secret in the client host (e.g., `hosts/nixos-n8n/secrets.yaml`)
   and re-apply that host too.

## Adding a new database

1. Add to `services.postgresql.ensureDatabases`.
2. Add a matching entry to `ensureUsers` (`ensureDBOwnership = true`).
3. Add an `authentication` rule for the new client host/subnet.
4. If passwords are managed by sops: add a secret to `postgresql-shared.yaml`
   and an `ALTER ROLE` line to the `one-shot-config` script.
5. Apply the client host with the new DB credentials.
