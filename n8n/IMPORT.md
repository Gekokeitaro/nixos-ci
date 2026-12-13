# Importing the workflows: what n8n 2.38.7 actually does

Measured on 2026-12-13 against a throwaway container (`docker.io/n8nio/n8n:2.38.7`,
fresh SQLite volume) on `nixos-n8n`. The production instance was only read (`list:workflow`).

## The facts

1. **An import without a workflow `id` fails.**
   ```
   n8n import:workflow --input=coreapi.json
   SQLITE_CONSTRAINT: NOT NULL constraint failed: workflow_entity.id
   ```
   The generated JSON used to carry no `id` (the UI assigned one). The CLI cannot.

2. **An import with an `id` is an upsert, not a duplicate.**
   Importing the same file twice left one workflow. Importing a second file with the same
   `id` and a different `name` updated the row in place:
   ```
   probe-1|probe-import   →   probe-1|probe-updated
   ```
   So a stable id makes the import safe to repeat.

3. **Import deactivates by default.** `--activeState=fromJson` reads the JSON `active`
   field; otherwise every imported workflow lands inactive. `n8n publish:workflow --id=<id>`
   publishes the current version.

4. **The five live ids** (from `n8n list:workflow` on the production instance):

   | File | Live id | Source |
   |---|---|---|
   | `core-run.json` | `j3hu5eE7KVHm7tRc` | exported from the instance |
   | `coreapi.json` | `nuXU3h6q6rlg5JuF` | generated |
   | `core-curator.json` | `0Q2QHLGQI4jSGRhA` | exported from the instance |
   | `core-reconcile.json` | `wzIeIumuZtjaAtuP` | exported from the instance |
   | `benchapi.json` | `FqUHrs9xouzxrTtf` | generated |

   They are pinned in the sources: the two generators emit `id`, the three exports carry it,
   and `check-code-nodes.js` asserts it. A changed id is a new workflow, not an update.

## The automation, when enabled

On `nixos-n8n`, after the container is up and the artifact is mounted at `/workflows`:

```nix
systemd.services.n8n-import = {
  after = ["n8n.service"];
  requires = ["n8n.service"];
  wantedBy = ["multi-user.target"];
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
    ExecStart = pkgs.writeShellScript "n8n-import" ''
      set -euo pipefail
      podman exec n8n n8n import:workflow --separate --input=/workflows
      for id in j3hu5eE7KVHm7tRc nuXU3h6q6rlg5JuF 0Q2QHLGQI4jSGRhA wzIeIumuZtjaAtuP FqUHrs9xouzxrTtf; do
        podman exec n8n n8n publish:workflow --id="$id"
      done
    '';
  };
};
```

- `--separate --input=/workflows` imports every `*.json` in the mount.
- The loop publishes all five: import deactivates, and a webhook/cron workflow that is
  inactive is silent.
- It runs on boot and on every switch; the upsert makes that safe. Do not run it on a timer:
  a workflow edit should ride a deploy, not a clock.

## What is not proven

- The test used SQLite. Production runs PostgreSQL; the CLI path is the same but the
  concurrency with a live execution is not measured. Before enabling, import a throwaway
  `id` into production, confirm the upsert, and delete it.
- Importing while an execution is in flight may replace the workflow under it; n8n handles
  the reload, but the door should be imported between phases, not while one is running.
- The JSON `active` field stays `false` on purpose; activation is the explicit publish step,
  never a field that a generator could flip by accident.

## The three exported templates

`core-run.json`, `core-reconcile.json` and `core-curator.json` are **source**, exported from
the live instance; nothing regenerates them. They are tracked in Git, which is the recovery
copy: `git log --oneline -- n8n/coreapi/core-run.json`, then `git checkout <commit> -- …`.

Two guards make a deletion loud instead of silent: `n8n/check.sh` refuses with the recovery
command when a template is missing, and `packages/n8n-workflows` fails to build because it
copies all three. Do not replace them with a copy step in a generator: a copy in two places
is the replica this layout removes.
