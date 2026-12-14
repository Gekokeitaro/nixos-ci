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

## The host has 1 GiB of RAM, and the CLI does not fit beside n8n

Measured 2026-12-13: the container reports **1024 MiB total**, and with n8n up it uses ~910 MiB
with ~113 MiB available. Running `podman exec n8n n8n list:workflow` — a second Node process
with the whole application — coincided with the host going down and the container hanging; it
was restarted by hand. The switch itself had been green, `healthz` 200 and the artifact mounted.

Consequence: **`podman exec n8n n8n import:workflow` is not safe while n8n runs on this host.**
The automation must not add a second application process to a 1 GiB LXC.

## The automation, when enabled

Three shapes, in order of preference on this host:

**A — the n8n REST API, from outside the container.** An HTTP client is a few hundred KB, not a
second Node application. `GET /api/v1/workflows` to read, `PUT /api/v1/workflows/{id}` to update;
needs an API key (user-owned) and a sandbox test first. This is the only shape that fits 1 GiB
without downtime.

### A in detail (public API 1.1.1 on n8n 2.38.7)

- **Auth:** `X-N8N-API-KEY` header. The key is created in *Settings → n8n API*, is a secret
  (0400, sops), and carries scopes. Needed: `workflow:read`, `workflow:update`,
  `workflow:activate`; `workflow:create` only to bootstrap a fresh instance.
- **Endpoints:** `GET /api/v1/workflows?limit=&cursor=` (250 max per page),
  `GET /api/v1/workflows/{id}`, `PUT /api/v1/workflows/{id}`,
  `POST /api/v1/workflows/{id}/activate` (optional body `{versionId}`), `…/deactivate`,
  `…/publish`, `…/unpublish`, `GET …/history`.
- **PUT body:** requires `name`, `nodes`, `connections`, `settings`. `id`, `active`,
  `createdAt`, `updatedAt`, `isArchived`, `versionId`, `triggerCount` are **readOnly** and are
  ignored if sent; `settings` accepts `executionOrder`, `callerPolicy`, `redactionPolicy`,
  `timezone` and ignores `binaryMode`. `additionalProperties: false`, so send only known fields.
- **POST** creates, but `id` is readOnly: **a fresh instance cannot be given the pinned ids**.
  The five ids exist on the current database; that is why PUT is the path here. A rebuilt
  instance needs the CLI import (option B) or a database restore.
- **Idempotent:** PUT by id is an update; repeating it is safe. A deleted workflow answers 404
  and needs the CLI path or a DB restore.
- **Cost:** the call is served by the running n8n process — no second Node process, a few
  hundred KB of JSON. On a 1 GiB host that is the difference between an import and an OOM.

**Procedure** (the shape, not applied): read the JSON, drop the readOnly fields, PUT it, and
check `active` in the response; if false, `POST …/activate` with the current `versionId` and
fail on any status other than 200. Run it from the host against `127.0.0.1:5678`; the API is
not exposed beyond the LAN.

### Activation

- **`active` is deprecated in the API.** The live signal is **`activeVersionId` non-null**;
  read it from `GET /workflows/{id}` or from the PUT response.
- **PUT republishes a published workflow by itself.** The docs say: *"If the workflow is
  published, the updated version will be automatically re-published unless `publishIfActive` is
  set to false."* In the service this is `publishIfActive` (default true from the public API):
  the save creates a new `versionId` and, if an active version existed, calls
  `activateWorkflow` with it. All five live workflows are published, so the PUT is enough.
- **Unpublished stays unpublished.** A workflow with no `activeVersionId` is saved as a draft;
  `POST /workflows/{id}/publish` (or `/activate`; same scope) puts a version live. The body is
  optional `{versionId}` — omit it for the current version.
- **Permissions:** publishing a *new* version requires `workflow:publish`; re-applying the
  version already live only needs editor scopes. The API key scope is `workflow:activate`.
- **409 is a webhook conflict**, not a transient error; another workflow claims the same path.
- **A failed activation rolls back to unpublished** (`active=false`, `activeVersionId=null`);
  it never leaves a half-registered trigger.
- **Webhook registration:** the old API bug where a published workflow's production webhook was
  not registered (#21614) was fixed upstream on 2026-03-23, first in ~2.14. This instance runs
  **2.38.7**, so the fix is in. Every webhook node still has to carry its `webhookId`; the door
  has four. Prove it with the probe below rather than trusting the version number.

So the loop is: PUT → read `activeVersionId` → if null, `publish` → hit the probe's production
webhook. No `podman exec`, no second Node process.

**Test before enabling:** create a probe workflow with `POST` (it has no published version, so
this also exercises the explicit publish), PUT it twice with a changed name, publish it, call
its webhook, unpublish, delete it, and watch `free -m` stay flat. That uses the key without
touching the five workflows.

### Measured on the live instance (2026-12-13)

The probe ran with a temporary key holding every `workflow:*` scope:

| Step | Status | Observation |
|---|---|---|
| `POST /workflows` (one webhook node) | 200 | `id` assigned, `activeVersionId` null; the server adds the node `webhookId` |
| `PUT` ×2 on the draft | 200 | same `id`, no duplicate; `activeVersionId` stays null |
| `POST …/publish` | 200 | `activeVersionId` set |
| `GET /webhook/probe` | **200** | production webhook registered — the #21614 bug is fixed here |
| `PUT` on the **published** workflow | 200 | **new `activeVersionId`, `active:true`**, webhook still 200 → PUT republishes by itself |
| `POST …/unpublish` | 200 | `activeVersionId` null |
| `DELETE` | 200 | gone |

Memory went 382 → 413 MB at peak and stayed flat; no second Node process. The demo "Playground"
published by the first attempt was unpublished afterwards.

Conclusion: for the five existing **published** workflows, **PUT is enough** — it creates a new
version and republishes it. `publish` is only needed for a draft; `create` is bootstrap, `delete`
is probe cleanup. The routine import needs `workflow:list`, `read`, `update`, `activate`.

**Applied 2026-12-13.** `n8n-import.service` on `nixos-n8n` runs that PUT loop on boot and when
`n8n-workflows` changes (`restartTriggers`). The first run finished `Result=success` and imported
the five — `j3hu5…`, `nuXU3…`, `0Q2Q…`, `wzIe…`, `FqUH…` — each with a new `activeVersionId`;
`healthz` 200 and 411/1024 MiB. It is not a timer, and it does not use `podman exec`.

**B — stop, import, start.** One Node process at a time, kept as recovery (not applied):

```nix
systemd.services.n8n-import = {
  after = ["podman-n8n.service"];
  requires = ["podman-n8n.service"];
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
    ExecStart = pkgs.writeShellScript "n8n-import" ''
      set -euo pipefail
      systemctl stop podman-n8n.service
      trap 'systemctl start podman-n8n.service' EXIT
      podman run --rm --entrypoint n8n -u 1000:1000 \
        -v /var/lib/containers/storage/volumes/n8n_data:/home/node/.n8n \
        -v /var/lib/n8n/workflows:/workflows:ro \
        docker.io/n8nio/n8n:${n8nVersion} import:workflow --separate --input=/workflows
    '';
  };
};
```

Downtime is the n8n start (~30 s). The volume name must be read from the host; the unit is a
sketch, not applied.

**C — raise the LXC to 2 GiB** (Proxmox, outside Nix), then the CLI in the live container is
viable and the original unit in the history can return.

Do not run the CLI in the live container on 1 GiB. The ids stay as pinned; the API path (A) is
the one applied, B and C are recovery.

## What is not proven

- The SQLite question is settled: the probe and the first import ran against PostgreSQL. The
  CLI path (B) is untested on this host and stays recovery-only.
- Importing while an execution is in flight may replace the workflow under it; n8n handles
  the reload, but the door is imported on a switch, so do not deploy `nixos-ci` while a phase
  is running.
- The JSON `active` field stays `false` on purpose; the unit publishes a draft explicitly
  (`publish`) and leaves a published workflow to the PUT's automatic republish.

## The three exported templates

`core-run.json`, `core-reconcile.json` and `core-curator.json` are **source**, exported from
the live instance; nothing regenerates them. They are tracked in Git, which is the recovery
copy: `git log --oneline -- n8n/coreapi/core-run.json`, then `git checkout <commit> -- …`.

Two guards make a deletion loud instead of silent: `n8n/check.sh` refuses with the recovery
command when a template is missing, and `packages/n8n-workflows` fails to build because it
copies all three. Do not replace them with a copy step in a generator: a copy in two places
is the replica this layout removes.

## A workflow edited in the UI

The first fork is which of the five was touched. `core-run.json`, `core-reconcile.json` and
`core-curator.json` are **source**, exported from the instance; `coreapi.json` and `benchapi.json`
are **generated** and never committed.

**An exported template (the door, the reconcile, the curator).**

1. Read the live one back on the host, where the key is (root, 0400, so `sudo`):
   ```bash
   sudo bash -c 'curl -s -H "X-N8N-API-KEY: $(cat /run/secrets/n8n_api_key)" \
     http://127.0.0.1:5678/api/v1/workflows/j3hu5eE7KVHm7tRc' > /tmp/core-run.json
   ```
   `podman exec n8n n8n export:workflow` is the one command not to use: a second Node process beside
   n8n on 1 GiB is the OOM measured above.
2. Trim the response to the fields the file carries — `id`, `name`, `nodes`, `connections`,
   `active`, `settings`, plus `pinData` where the file has it. The rest (`createdAt`, `versionId`,
   `updatedAt`, …) is readOnly, the import strips it anyway, and committing it turns every later
   export into a whole-file diff.
3. Keep the `id`. It is the key the import upserts by, and a changed id is a new workflow.
4. `bash n8n/check.sh` from the `nixos-ci` root: both generators and both code-node harnesses, into
   a directory of their own, so a stale file in the tree cannot make it pass.
5. Commit, then **dispatch** `.forgejo/workflows/deploy-n8n.yml` from Forgejo Actions, against
   `main`. It is dispatch-only on purpose — a switch restarts n8n — so a push does not deploy it.
6. Verify on the host: `journalctl -u n8n-import` shows one `imported <file> id=<id>` line per file,
   and `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5678/healthz` answers `200`.

**A generated workflow (the forms: `LLM eval · coreapi`, `benchapi`).** Steps 4-6 are the same;
step 2 is instead: do not commit the JSON. Fold the edited Code nodes into
`n8n/coreapi/gen-core-workflows.js` or `n8n/benchapi/gen-bench-workflows.js` and regenerate.

**An edit that never reaches Git dies at the next switch.** `system.activationScripts.n8nWorkflows`
removes `/var/lib/n8n/workflows` and copies the store artifact in, and `n8n-import` PUTs those files
on every boot. A UI edit survives until then and no longer, and nothing warns.

**There is no drift check between Git and the live database.** What exists is identity by
construction (the host holds a copy of the store path), the per-file `imported` line, and the gates
above. To see a difference by hand:
`nix build .#n8n-workflows && diff -r result/ /var/lib/n8n/workflows/`, on the host.
