# FMEA — the ten failure modes that matter

Scored S (severity) × O (occurrence) × D (detectability, higher is harder to see),
each 1–5. RPN orders the list; the mitigation names the file or the unit that owns
it. This is a working document: an entry is deleted when its mitigation is a test,
not a paragraph.

| # | Mode | What happens | S | O | D | RPN | Mitigation |
|---|---|---|---:|---:|---:|---:|---|
| 1 | Fence absent after reboot | `pi-fence` is oneshot; a boot where it fails leaves `pi-runner` unfenced, and a run reaches the LAN | 4 | 2 | 3 | 24 | `pi-run` runs `pi-fence-check` and refuses; `deploy-pi-agent` verifies it; **missing: an alert when the unit is not active** |
| 2 | Label event dropped in silence | A dedupe that compares empty strings drops every label-driven build (happened 2026-12-12) | 3 | 2 | 4 | 24 | Fixed in `core-run.json`; the door's dedupe is exercised by the live runs; add a synthetic redelivery to the checkers |
| 3 | Numeric drift in an instrument | A "faster" script measures differently; the table is quoted as a preset (26 FIX commits in `scripts/`) | 3 | 2 | 4 | 24 | `-n` goldens and the winner-not-the-float rule; **missing: `tests/plan-diff.sh`** |
| 4 | Cancel does not stop the unit | `pi:cancel` marks the record but the systemd unit keeps running (happened 2026-12-10) | 2 | 3 | 3 | 18 | Fixed through the sudoers rule and `stopCancelledUnit`; test covers it |
| 5 | Disk fills with runs | `battery/runs` is 6.88 GB and grows; a full disk breaks a battery mid-write | 3 | 2 | 3 | 18 | `tools/prune-runs.sh` (logs only); **missing: sessions retention** — the backup and its weekly restore drill landed 2026-12-14 |
| 6 | Token expired or rotated | Forgejo answers 401; `pi-land` fails the phase, the note blames the model | 3 | 2 | 3 | 18 | One token per actor, 0400; rotation is tracked in the Forgejo issues; a 401 is named, not retried |
| 7 | n8n runner dead | Every Code node times out; the door looks idle and no phase starts | 2 | 3 | 3 | 18 | Runner token fixed 2026-12-10; **missing: a health probe on the runner, not on n8n** |
| 8 | OOM over the 16 GiB ceiling | A model plus KV plus a second process crosses the cgroup; the container OOMs and takes llama-swap | 4 | 2 | 2 | 16 | 16 GiB rule, `llama-fit-params` pre-check, margins in `measurements/`; one GGUF at a time |
| 9 | Run record lost update | A poll's `Save` overwrites the final state; the run reads `running` forever (fixed 2026-12-09) | 3 | 2 | 2 | 12 | Compare-and-swap in `store.Save`; 367 polls over a live run did not revert it |
| 10 | GPU enters slow mode | `tg64` collapses; every arm reads low and the preset is wrong | 3 | 2 | 2 | 12 | `SLOW_FACTOR=0.7` around every step; `tg64` 11.65 after the 2026-12-13 deploy |
| — | 409 loop on a finished folder | A retry loop retried a permanent refusal 40 times (fixed 2026-12-12) | 1 | 3 | 3 | 9 | The busy check sends it to `Record refused`; closed |

## The three that are still paragraphs

1. **Fence alert** — a check that `pi-fence` is active, run by the door's curator or a
   systemd timer, with one line on the wiki when it is not.
2. **Sessions retention** — a policy, not a script: which runs are evidence after
   90 days, and what a backup restores. `prune-runs.sh` deliberately does not delete
   `sessions/`.
3. **Plan goldens** — `tests/plan-diff.sh` on the host, no GPU: `-n` for every GGUF in
   `/models`, diff against a recorded plan. It is the gate the strangler needs.
