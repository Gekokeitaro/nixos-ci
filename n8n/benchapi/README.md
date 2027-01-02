# n8n workflow for `benchapi`

One workflow, six sections separated by sticky notes: **bench**, **spec**, **ctx**, a **one-off
stage**, an **observe** page, and the **report page**. Generated, not hand-edited: `benchapi.json`
is a build artifact and is not committed, so the change goes in the generator. From the
`nixos-ci` root:

```bash
nix build .#n8n-workflows                     # writes the five JSONs to result/
bash n8n/check.sh                             # generates into a temp dir, runs both checkers
podman exec n8n n8n import:workflow --input=/workflows/benchapi.json
```

The import stays manual: the host installs the built JSON into `/var/lib/n8n/workflows`, mounted
read-only at `/workflows` in the container (`hosts/nixos-n8n/configuration.nix`).

The generator refuses to write a workflow whose connections name a node that does not exist; the
checker runs every Code node against hand-made inputs (20 assertions: dropdowns built and degraded,
id → path, bare paths completed, ceiling vs ladder, broken knobs refused, the row and the page).

## Why two forms per section

n8n renders a form **before** the workflow runs, so a dropdown cannot be filled from an API call.
Each section therefore starts with an empty trigger ("paso 1 de 2"); continuing runs the calls and
opens a **next form page** whose fields are the JSON the previous node built. That page is where the
knobs are chosen and the run is launched. The report uses the same two steps for its search
criteria, and ends on a **form ending** page whose HTML comes from the query.

## Sections and order

| Section | Trigger | Runs | Poll |
|---|---|---|---|
| Bench | form | `battery` | 2 min |
| Spec | form | `probe` if arms, else `spec-grid` | 5 min |
| Ctx | form | `ceiling`, or `ladder` with any ladder field | 5 min |
| One | form | any of the five stages, knobs in JSON | 2 min |
| Estado | form | nothing — reads `GET /runs` and the chosen run | — |
| Report | form | data table query, no run | — |

`bench → .nix → deploy → OmniRoute → spec → ctx`: bench measures the file and gives `-b/-ub`, speed
and `VmHWM`, which decides the `.nix`. Spec and ctx run against a served model; ctx is last because
the window depends on the quant and the spec path already chosen. Each sticky repeats this.

The forms name every input the loop used by hand: **Bench** takes `threads` (empty = the
instrument's `1`; `8` to read `-b/-ub` at the count the server serves with), **Spec** takes `probe
arms` (memory), `phases` (`types`, `nmax`, `pmin`, `ngram`, `mix` — the script's shortcuts) or `refine
axis`, refusing the pairs that name different calls, and **One** lists all six stages, `mtp-head`
included. `mtp-head` answers `embedded` / `absent` / `error`; `absent` is the only answer that asks
for a draft model. The one thing still hand-run is `-n`/`DRYRUN=1`: a dry run prints no closing line,
so the API would record it `failed`.

### Checked ladders

Use the **Ctx** fields or select `ladder` in **One** and paste the equivalent
knobs. Both validate before `POST /runs`. Example (replace the fit estimate
and projector path with measured inputs):

```json
{"depths":[4096],"arms":"none","probe":"image","fit_mib":13500,
 "common":"--ctx-size 32768 --mmproj /models/m/mmproj.gguf","turn":32,"turns":2}
```

`image` pairs a fixed blue PNG with a text control. A projector requires
`arms: "none"`; keep DFlash separate, including the `-mm` and `-mmu`
projector aliases on legacy fills. `retrieval` checks a session key.
Routine text fills through 16384 can omit `probe` and `fit_mib`. Deeper
requests always use retrieval: send `[32768]` alone, then `[49152]` with
`previous_depth: 32768`, then `[61440]` with `previous_depth: 49152`.
Attest the preceding depth only after reviewing its evidence.

For checked runs supply `fit_mib` from 1 to 14336 (16 GiB minus 2 GiB reserve)
and the served `--ctx-size` in `common`: 32768, 49152 or 65536. Both forms
require `max(depths) + turn + 256 * turns + 255 + overhead < ctx`.
`turn` defaults to 16 output tokens, `turns` to zero extra blocks. Allow
255 tokens for rounding and 2048 for image framing (256 otherwise).
The runner checks the calibrated blocks and actual served context.

The completion page and **Report** show `tables.evidence` by run and turn:
requested depth, actual input and completion tokens, served context, answers,
encoding evidence, RSS change from turn zero, peak process VmHWM and available
memory. The row stores the validated knobs, including inferred retrieval.
For a completed retrieval run, both pages check every requested arm and
depth in runner order, with extra turns only on each arm's last depth.
Each turn needs the same six-digit key for that depth, increasing input
usage, bounded output, the requested window and memory readings. A bare
`verified` flag or missing request metadata cannot establish retrieval.

Every completion page carries the same style block (`.wrap`, `.card`, state chips) and one shape:
title, metadata grid, the evidence in cards, the log behind a `<details>`. The report ends with
**three presets for the .nix**, one per objective the loop trades between, followed by the evidence
cards:

| Preset | The battery row it takes | Why |
|---|---|---|
| más rápido | highest `tg64`, tie on `pp` | generation speed |
| mejor prefill | highest `pp` among rows within 3 % of the fastest `tg64` | prompt speed without leaving the speed class |
| menos VRAM | lowest `vram` in that same class | memory, which is what decides the window later |

Only *fixed* rows compete (`-b`/`-ub` naming one value each); a sweep is skipped, because the cell it
reports has no name. Each preset carries the same tail — the grid's winning `spec_flags` with its
`TEMP`, and the `--ctx-size` the ceiling won — because both were measured on top of this file. One
row can win two objectives: it is printed once, with both labels.

The printed limits: the battery measures at `-t 1` while the server serves with 8 threads, so the
`-b/-ub` pair is reconfirmed at 8 (`threads=8`) before it is quoted; and `vram` is the peak the arm's
own table printed, not the ceiling's `VmHWM`. Rows written before `vram` existed simply do not offer
the third preset.

**Estado** exists for a run nobody in this browser started — another person's, or one whose n8n
execution is gone (a restart, a closed tab). It lists `GET /runs` straight from the host's store, so
it needs no record of the launch: pick the run, read its state, verdict and the tail of its log.
The GGUF is named by the script's sidecar (`tables.model`) and therefore only once the run has
ended; a live run is known by its id, stage and log. Cancel is still `POST /runs/{id}/cancel`.

## Choosing the model

`GET /models` on `benchapi` lists the llama-swap entries: `{id, path}` per model, read from the
config llama-swap runs with. The dropdown shows **`id — file.gguf`**, because bench measures a file
and two quants of the same id are different files; a model with no file (a proxy) is left out. The
id is resolved to its GGUF **before** calling the API, because `POST /runs` takes a path, never an
id.

A GGUF that is not in any `.nix` yet has no id: the second field takes its path
(`/models/<folder>/<file>.gguf`); a bare `<folder>/<file>.gguf` is completed and a path that names a
folder is refused. The run is recorded with `model_id` empty, and the record's `gguf` column carries
the path — which is what the report searches, so a GGUF with no `.nix` is readable there as soon as
its row exists.

## Why the forms do not ask for a login

`n8nUserAuth` on a form trigger runs n8n's OAuth2 consent flow, and `n8n-oauth-session` is a
`Secure` cookie: on a plain-HTTP instance the browser drops it and the page answers *"Invalid or
expired authorization session"* (n8n issue #34955). These forms use `authentication: none`, so the
URL is the permission — it is a LAN tool, and `benchapi`'s bearer token still gates every
measurement. Keep the workflow inactive when not in use, or put n8n behind HTTPS if the form must
require a session.

## Why the page sets its own colours

A completion page is rendered inside n8n's form shell, not on a blank document. In a browser in
dark mode that shell leaves `body{color:#fff}` while the page background stays light, and a style
block that only sets layout inherits **white text on white** — the page looks empty although the
`<style>` is in the DOM and applied. So `.wrap` declares its own `color` and `background`, and every
rule that matters (`card`, `th`, `pre`, `code`, `chip`) names a colour instead of inheriting one.
The markup is plain HTML underneath: without the style block it still reads as headings, tables and
`<pre>`.

## Why the record read sets `alwaysOutputData`

An empty data table returns **zero items**, and in n8n a branch with zero items ends before the Form
Ending runs — the browser then gets n8n's own "response recorded" screen. `alwaysOutputData` makes
the node emit one empty item, the page filters rows without a `run_id`, and it can say "no
measurements" instead of showing nothing.

## The record

The generator uses `bench_runs` by name unless `N8N_BENCH_RUNS_TABLE_ID` is set.
For the existing `bench runs` table, generate all four writers and the reader with
`N8N_BENCH_RUNS_TABLE_ID=biBLyebN7xLi9EhC node n8n/benchapi/gen-bench-workflows.js`.
`bench_runs.csv` in this folder is the
table: its header is the columns and its one row is the first real battery, so creating the table and
seeding it is one import (**Data tables → Create → Import CSV**, name it `bench_runs`). From scratch,
the columns are:

| Column | Type |
|---|---|
| `run_id` | String |
| `stage` | String |
| `model_id` | String |
| `gguf` | String |
| `knobs` | String (JSON) |
| `state` | String |
| `verdict` | String |
| `result` | String (JSON) |
| `duration_s` | Number |
| `created` | String (ISO 8601) |
| `tables` | String (JSON) |

`tables` is the script's sidecar (`result.json`) as it landed — the complete measurement, including
the flags that won: battery `rows[].args`, spec `rows[].spec_flags`, ceiling `arm_results[].ctx`.
The report reads the recipe from it, so the record is self-contained and the host is not asked for
each run. Empty for a row written before the column existed.

Logs are **not** copied: `benchapi` keeps `run.json`, `log.txt` and `result.json` under
`/var/lib/benchapi/runs/<run_id>` on the host, and the table stores the id. The report links back to
that path.

The report searches by `gguf`, not by `model_id`: every row carries the file it measured, so a bench
of a GGUF that has no `.nix` yet is found by typing its path. `model_id` is only what the catalog
could resolve at the time and stays empty for such a run. A run that never reached the table — its
workflow died mid-execution — is still readable in **Estado**, which reads the host's store.

## Importing

1. Import `benchapi.json` in n8n (`podman exec n8n n8n import:workflow
   --input=/workflows/benchapi.json`). It arrives inactive.
2. The HTTP nodes are bound to the instance's **Header Auth** credential `N8N to BenchAPI`
   (id `1a30QVi9asSmSrTR`), so nothing is left unbound: it holds
   `Authorization: Bearer <token>`, and the `Bearer ` prefix is part of the value. On another
   instance, import the credential first and repoint these nodes at its id.
3. Create the `bench_runs` data table by importing `bench_runs.csv` (it carries the columns and the
   first run), or from scratch with the columns above.
4. Activate and open any of the six forms.

## Limits the workflow encodes

16 GiB of process memory, a 32k floor and a 64k ceiling for this cycle (`ceiling=65536` in the ctx
form). A `battery` run above 4 GiB cannot sit in VRAM because of the carve-out, so its numbers are
unified-memory numbers.

## Open

- Postgres replaces the data table when the record outgrows it: `db/schema.sql` in
  `llama-bench-runner` is the plan, `ai-tests/db/` the pattern.
- A stage's winner is measured, not blessed: the report shows the last verdict per stage and leaves
  the deployment decision to a person.
