#!/usr/bin/env bash
# Public-seam tests for task phases: run the rendered launcher against a fake cage and check
# its exit status, the task record, and the immutable wiki snapshot each run leaves.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

root=$tmp/agent
fake=$tmp/bin
mkdir -p "$root/harness/battery/bin" "$root/.pi/agent" "$fake"
printf '{"providers":[{"models":[{"id":"test/model"}]}]}\n' >"$root/.pi/agent/models.json"

real_grep=$(command -v grep)
real_id=$(command -v id)
node_bin=$(command -v node)

cat >"$fake/grep" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do
  [ "\$a" = /proc/self/cgroup ] && exit 0
done
exec "$real_grep" "\$@"
EOF
cat >"$fake/id" <<EOF
#!/usr/bin/env bash
if [ "\$1" = -un ]; then printf 'pi-runner\n'; exit 0; fi
exec "$real_id" "\$@"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' >"$fake/pi-fence-check"

# A minimal jq stand-in lets the task flow run where jq is absent; the real host uses jq.
if ! command -v jq >/dev/null 2>&1; then
printf '#!%s\n' "$node_bin" >"$fake/jq"
cat >>"$fake/jq" <<'JS'
const fs = require("fs");
const args = process.argv.slice(2);
const flags = {};
const pos = [];
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--arg" || a === "--argjson") {
    flags[args[i + 1]] = a === "--argjson" ? JSON.parse(args[i + 2]) : args[i + 2];
    i += 2;
  } else if (["-e", "-n", "-R", "-s", "-r"].includes(a)) {
    flags[a] = true;
  } else {
    pos.push(a);
  }
}
if (flags["-e"]) {
  const file = pos[pos.length - 1];
  let doc = {};
  try { doc = JSON.parse(fs.readFileSync(file, "utf8")); } catch { process.exit(1); }
  const ids = [];
  for (const p of doc.providers || []) for (const m of p.models || []) if (m && m.id) ids.push(m.id);
  process.exit(ids.includes(flags.m) ? 0 : 1);
}
if (flags["-R"]) {
  const lines = fs.readFileSync(0, "utf8").split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  for (const line of lines) console.log(JSON.stringify(line));
  process.exit(0);
}
if (flags["-s"]) {
  const raw = fs.readFileSync(0, "utf8").trim();
  let out = [];
  if (raw) {
    try { out = JSON.parse(raw); if (!Array.isArray(out)) out = [out]; }
    catch { out = raw.split("\n").filter(Boolean).map(line => JSON.parse(line)); }
  }
  console.log(JSON.stringify(out));
  process.exit(0);
}
if (flags["-n"]) {
  const argv = flags.argv || [];
  if (flags.stage === "task" && Object.prototype.hasOwnProperty.call(flags, "error") && flags.slug) {
    console.log(JSON.stringify({
      plan: { argv, env: [] },
      run: {
        id: flags.id, stage: flags.stage, state: flags.state, created: flags.created,
        started: flags.started, ended: flags.ended, duration_s: flags.duration,
        exit: flags.exit, verdict: null, result: null, phase: flags.phase,
        slug: flags.slug, unit: flags.unit || null, log_bytes: flags.log_bytes,
        error: flags.error === "" ? null : flags.error,
      },
    }, null, 2));
  } else {
    console.log(JSON.stringify({
      state: flags.state, task: flags.task, phase: flags.phase, handoff: flags.handoff,
      exit_code: flags.code,
    }, null, 2));
  }
  process.exit(0);
}
process.exit(0);
JS
chmod +x "$fake/jq"
fi
chmod +x "$fake/grep" "$fake/id" "$fake/pi-fence-check"

cat >"$root/harness/battery/bin/pi-guard" <<'SH'
#!/usr/bin/env bash
set -eu
brief_arg=${@: -1}
sdir= sid=
while [ $# -gt 0 ]; do
  case "$1" in
    --session-dir) sdir=$2; shift 2;;
    --session-id) sid=$2; shift 2;;
    *) shift;;
  esac
done
work=${SANDBOX_WORK:?} hand=${SANDBOX_HANDOFF:?} phase=${TEST_PHASE:?}
doc=$hand/$phase.md
wiki=$work/wiki.md
printf '%s\n' "$brief_arg" >"$TEST_ROOT/brief-$phase"
write_docs() {
  printf 'handoff %s\n' "$phase" >"$doc"
  printf 'facts %s\n' "$phase" >"$wiki"
}
case "${TEST_SCENARIO:?}" in
  ok)
    printf 'handoff %s\n' "$phase" >"$doc"
    if [ "$phase" != curate ]; then printf 'facts %s\n' "$phase" >"$wiki"; fi
    ;;
  changed)
    printf 'handoff %s\n' "$phase" >"$doc"
    printf 'changed facts\n' >"$wiki"
    ;;
  no-handoff)
    printf 'facts %s\n' "$phase" >"$wiki"
    ;;
  no-wiki)
    printf 'handoff %s\n' "$phase" >"$doc"
    ;;
  blank-handoff)
    printf ' \n' >"$doc"
    printf 'facts %s\n' "$phase" >"$wiki"
    ;;
  blank-wiki)
    printf 'handoff %s\n' "$phase" >"$doc"
    printf ' \n\t\n' >"$wiki"
    ;;
  symlink-handoff)
    printf 'outside\n' >"$TEST_ROOT/outside-handoff.md"
    ln -s "$TEST_ROOT/outside-handoff.md" "$doc"
    printf 'facts %s\n' "$phase" >"$wiki"
    ;;
  symlink-wiki)
    printf 'handoff %s\n' "$phase" >"$doc"
    printf 'outside\n' >"$TEST_ROOT/outside-wiki.md"
    ln -s "$TEST_ROOT/outside-wiki.md" "$wiki"
    ;;
  directory-wiki)
    printf 'handoff %s\n' "$phase" >"$doc"
    mkdir "$wiki"
    ;;
  directory-handoff)
    mkdir "$doc"
    printf 'facts %s\n' "$phase" >"$wiki"
    ;;
  blocked)
    write_docs
    printf 'Need a decision?\n' >"$work/BLOCKED.md"
    ;;
  symlink-blocked)
    write_docs
    printf 'TOPSECRET\n' >"$TEST_ROOT/outside-blocked.md"
    ln -s "$TEST_ROOT/outside-blocked.md" "$work/BLOCKED.md"
    ;;
  degenerated)
    printf 'Response was truncated\n'
    exit 1
    ;;
  unflushed)
    # The Gemma shape: a tool result closed the last session event, then one turn ran
    # until the phase cap cut it. The session holds no trace of the open turn.
    printf '{"type":"message","message":{"role":"toolResult","toolName":"read","content":[]}}\n' >"$sdir/$sid.jsonl"
    touch -d "@$(( $(date +%s) - 700 ))" "$sdir/$sid.jsonl"
    exit 124
    ;;
  unflushed-recent)
    # Same shape, but the session moved recently: the cap cut ordinary work, not a
    # degenerate turn, so the phase stays failed.
    printf '{"type":"message","message":{"role":"toolResult","toolName":"read","content":[]}}\n' >"$sdir/$sid.jsonl"
    exit 124
    ;;
  unflushed-answer)
    # The last closed event is an answer, not a tool result: a cap cut after an answer
    # is not an unflushed turn.
    printf '{"type":"message","message":{"role":"assistant","content":[{"type":"text","text":"done"}]}}\n' >"$sdir/$sid.jsonl"
    touch -d "@$(( $(date +%s) - 700 ))" "$sdir/$sid.jsonl"
    exit 124
    ;;
  timeout-ok)
    write_docs
    exit 124
    ;;
  timeout-nowiki)
    printf 'handoff %s\n' "$phase" >"$doc"
    exit 124
    ;;
  timeout-ok-137)
    write_docs
    exit 137
    ;;
  timeout-nowiki-137)
    printf 'handoff %s\n' "$phase" >"$doc"
    exit 137
    ;;
  retry)
    if [ ! -e "$TEST_COUNT" ]; then
      : >"$TEST_COUNT"
      printf 'stale\n' >"$work/stale.md"
      printf 'first run facts\n' >"$wiki"
      printf '{"responseModel":"keepalive"}\n' >"$sdir/$sid.jsonl"
      exit 0
    fi
    if [ -e "$work/stale.md" ]; then
      printf 'handoff with stale scratch\n' >"$doc"
      printf 'stale survived retry\n' >"$wiki"
    else
      printf 'handoff after retry\n' >"$doc"
      printf 'second run facts\n' >"$wiki"
    fi
    ;;
  retry-nowiki|keepalive-blocked|keepalive-blank)
    if [ ! -e "$TEST_COUNT" ]; then
      : >"$TEST_COUNT"
      case "$TEST_SCENARIO" in
        keepalive-blocked) printf 'Need a decision?\n' >"$work/BLOCKED.md" ;;
        keepalive-blank) printf ' \t\n' >"$work/BLOCKED.md" ;;
      esac
      printf 'first handoff\n' >"$doc"
      printf '{"responseModel":"keepalive"}\n' >"$sdir/$sid.jsonl"
      exit 0
    fi
    if [ -e "$doc" ]; then
      printf 'old handoff survived retry\n' >"$doc"
      printf 'old wiki survived retry\n' >"$wiki"
    else
      printf 'second handoff\n' >"$doc"
      printf 'second wiki after retry\n' >"$wiki"
    fi
    ;;
  *)
    printf 'unknown TEST_SCENARIO: %s\n' "$TEST_SCENARIO" >&2
    exit 2
    ;;
esac
SH

run_path="$fake:/usr/bin:/bin"
node - "$repo" "$root" "$tmp/lock" "$run_path" "$tmp/pi-run" <<'JS'
const fs = require("fs");
const [repo, root, lock, runPath, out] = process.argv.slice(2);
let s = fs.readFileSync(repo + "/hosts/nixos-pi-agent/modules/pi-runner/lib/pi-run.sh", "utf8");
const docs = fs.readFileSync(repo + "/hosts/nixos-pi-agent/modules/pi-runner/lib/task-docs.sh", "utf8");
const values = {
  "@ROOT@": root,
  "@LOCK@": lock,
  "@SYSTEMD@": "/bin",
  "@RUN_PATH@": runPath,
  "@HARNESS_REV@": "test-rev",
  "@EXTENSIONS@": "[]",
  "@TASK_DOCS@": docs,
};
for (const [key, value] of Object.entries(values)) s = s.split(key).join(value);
// Only the watcher's wall-clock sleeps are shortened: the logic is the production script.
s = s.replace(/sleep 20/g, "sleep 0").replace(/sleep 5/g, "sleep 0.05");
fs.writeFileSync(out, s);
JS

pass=0
fail=0
label=
ok() {
  if "$@"; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf 'FAIL %s\n' "$label"
  fi
}
not_ok() {
  if "$@"; then fail=$((fail + 1)); printf 'FAIL %s\n' "$label"
  else pass=$((pass + 1))
  fi
}
same() {
  if [ "$1" = "$2" ]; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf 'FAIL %s (got %s, want %s)\n' "$label" "$1" "$2"
  fi
}
contains() {
  if grep -qF -- "$2" "$1"; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf 'FAIL %s (missing %s in %s)\n' "$label" "$2" "$1"
  fi
}

new_task() {
  task=$1
  rm -rf "$root/work/$task"
  mkdir -p "$root/work/$task"/clone "$root/work/$task"/work "$root/work/$task"/sessions \
    "$root/work/$task"/tmp "$root/work/$task"/handoff
}

invoke() {
  local phase=$1 role=$2 scenario=$3 rid=${4:-}
  local args=(--inside task --task "$task" --phase "$phase" --role "$role" --model test/model)
  [ -n "$rid" ] && args+=(--run-id "$rid")
  set +e
  TEST_ROOT="$root" TEST_SCENARIO="$scenario" TEST_PHASE="$phase" TEST_COUNT="$tmp/count-$task" \
    PATH="$fake:$PATH" bash "$tmp/pi-run" "${args[@]}" >"$tmp/out" 2>&1
  RC=$?
  set -e
}

new_task tbad
label="an unsafe run id is refused before a task starts"
invoke plan planner ok "../escape"
same "$RC" "2"
contains "$tmp/out" "run-id"
not_ok test -e "$root/work/tbad/run.json"

label="a run id with a slash is refused"
invoke plan planner ok "bad/id"
same "$RC" "2"
not_ok test -e "$root/work/tbad/run.json"

new_task t7
label="a phase with handoff and wiki succeeds with its run id"
invoke plan planner ok run-one
same "$RC" "0"
contains "$root/work/t7/run.json" '"state": "done"'
same "$(cat "$root/work/t7/artifacts/run-one/wiki.md")" "facts plan"
same "$(stat -c %a "$root/work/t7/artifacts/run-one/wiki.md")" "640"
same "$(stat -c %a "$root/work/t7/artifacts/run-one")" "750"
contains "$tmp/out" "task done: t7/plan"

label="a second run keeps its own wiki beside the first and scratch was reset"
invoke plan planner changed run-two
same "$RC" "0"
same "$(cat "$root/work/t7/artifacts/run-one/wiki.md")" "facts plan"
same "$(cat "$root/work/t7/artifacts/run-two/wiki.md")" "changed facts"

label="a duplicate run id cannot overwrite the earlier snapshot"
invoke plan planner changed run-one
same "$RC" "6"
contains "$root/work/t7/run.json" '"state": "failed"'
contains "$root/work/t7/run.json" "no wiki snapshot"
same "$(cat "$root/work/t7/artifacts/run-one/wiki.md")" "facts plan"

new_task t8
label="missing wiki fails a phase that exited zero"
invoke plan planner no-wiki run-missing
same "$RC" "4"
contains "$root/work/t8/run.json" '"state": "failed"'
contains "$root/work/t8/run.json" "no wiki"
not_ok test -e "$root/work/t8/artifacts/run-missing/wiki.md"

new_task t9
label="blank wiki fails a phase"
invoke plan planner blank-wiki run-blank
same "$RC" "4"
contains "$root/work/t9/run.json" '"state": "failed"'
not_ok test -e "$root/work/t9/artifacts/run-blank/wiki.md"

new_task t10
label="a symlinked wiki is not a document"
invoke plan planner symlink-wiki run-link
same "$RC" "4"
contains "$root/work/t10/run.json" '"state": "failed"'
not_ok test -e "$root/work/t10/artifacts/run-link/wiki.md"

new_task t10b
label="a symlinked handoff is not a document"
invoke plan planner symlink-handoff run-handoff-link
same "$RC" "4"
contains "$root/work/t10b/run.json" "no handoff"
not_ok test -e "$root/work/t10b/artifacts/run-handoff-link/wiki.md"

new_task t10c
label="a directory in place of the wiki fails"
invoke plan planner directory-wiki run-wiki-dir
same "$RC" "4"
contains "$root/work/t10c/run.json" "no wiki"
not_ok test -e "$root/work/t10c/artifacts/run-wiki-dir/wiki.md"

new_task t10d
label="a directory in place of the handoff fails"
invoke plan planner directory-handoff run-handoff-dir
same "$RC" "4"
contains "$root/work/t10d/run.json" "no handoff"
not_ok test -e "$root/work/t10d/artifacts/run-handoff-dir/wiki.md"

new_task t10e
label="a blank handoff fails even with a wiki"
invoke plan planner blank-handoff run-blank-handoff
same "$RC" "4"
contains "$root/work/t10e/run.json" "no handoff"
not_ok test -e "$root/work/t10e/artifacts/run-blank-handoff/wiki.md"

new_task t11
label="missing handoff fails even with a wiki"
invoke plan planner no-handoff run-nohandoff
same "$RC" "4"
contains "$root/work/t11/run.json" "no handoff"
not_ok test -e "$root/work/t11/artifacts/run-nohandoff/wiki.md"

new_task t12
label="the cap closing before the wiki leaves the phase failed"
invoke plan planner timeout-nowiki run-timeout
same "$RC" "124"
contains "$root/work/t12/run.json" '"state": "failed"'
not_ok test -e "$root/work/t12/artifacts/run-timeout/wiki.md"

new_task t12c
label="the cap closing after both documents still succeeds for exit 137"
invoke plan planner timeout-ok-137 run-timeout-ok-137
same "$RC" "0"
contains "$root/work/t12c/run.json" '"state": "done"'
same "$(cat "$root/work/t12c/artifacts/run-timeout-ok-137/wiki.md")" "facts plan"

new_task t12d
label="the cap closing without a wiki fails for exit 137"
invoke plan planner timeout-nowiki-137 run-timeout-nowiki-137
same "$RC" "137"
contains "$root/work/t12d/run.json" '"state": "failed"'
not_ok test -e "$root/work/t12d/artifacts/run-timeout-nowiki-137/wiki.md"

new_task t12b
label="the cap closing after both documents still succeeds and snapshots"
invoke plan planner timeout-ok run-timeout-ok
same "$RC" "0"
contains "$root/work/t12b/run.json" '"state": "done"'
same "$(cat "$root/work/t12b/artifacts/run-timeout-ok/wiki.md")" "facts plan"

new_task t13
label="curate still succeeds without a wiki snapshot"
invoke curate curator ok cur-run
same "$RC" "0"
contains "$root/work/t13/run.json" '"state": "done"'
not_ok test -e "$root/work/t13/artifacts/cur-run/wiki.md"

new_task t14
label="BLOCKED keeps priority over a complete handoff and wiki"
invoke plan planner blocked run-blocked
same "$RC" "5"
contains "$root/work/t14/run.json" '"state": "failed"'
contains "$root/work/t14/run.json" "Need a decision?"
not_ok test -e "$root/work/t14/artifacts/run-blocked/wiki.md"

new_task t15
label="degeneration keeps priority over the failure"
invoke plan planner degenerated run-degen
same "$RC" "1"
contains "$root/work/t15/run.json" '"state": "degenerated"'
contains "$tmp/out" "pi-run: degenerated:"
not_ok test -e "$root/work/t15/artifacts/run-degen/wiki.md"

new_task t15b
label="a cap-cut phase whose session went silent is degenerated"
invoke plan planner unflushed run-unflushed
same "$RC" "124"
contains "$root/work/t15b/run.json" '"state": "degenerated"'
contains "$root/work/t15b/run.json" "unflushed"
contains "$tmp/out" "pi-run: degenerated:"
not_ok test -e "$root/work/t15b/artifacts/run-unflushed/wiki.md"

new_task t15c
label="a cap-cut phase with a recent session stays failed"
invoke plan planner unflushed-recent run-unflushed-recent
same "$RC" "124"
contains "$root/work/t15c/run.json" '"state": "failed"'
not_ok grep -qF '"state": "degenerated"' "$root/work/t15c/run.json"
not_ok grep -qF "pi-run: degenerated:" "$tmp/out"

new_task t15d
label="a cap-cut phase whose last event is an answer stays failed"
invoke plan planner unflushed-answer run-unflushed-answer
same "$RC" "124"
contains "$root/work/t15d/run.json" '"state": "failed"'
not_ok grep -qF '"state": "degenerated"' "$root/work/t15d/run.json"
not_ok grep -qF "pi-run: degenerated:" "$tmp/out"

new_task t16
label="keepalive retry wipes scratch and snapshots only the second attempt"
invoke plan planner retry run-retry
same "$RC" "0"
same "$(cat "$root/work/t16/artifacts/run-retry/wiki.md")" "second run facts"
contains "$tmp/out" "retrying the phase once"
contains "$root/work/t16/run.json" '"state": "done"'

new_task t16b
label="a keepalive phase with a handoff but no wiki retries and drops the old handoff"
invoke plan planner retry-nowiki run-retry-nowiki
same "$RC" "0"
same "$(cat "$root/work/t16b/handoff/plan.md")" "second handoff"
same "$(cat "$root/work/t16b/artifacts/run-retry-nowiki/wiki.md")" "second wiki after retry"
contains "$tmp/out" "retrying the phase once"
contains "$root/work/t16b/run.json" '"state": "done"'

new_task t16c
label="a keepalive without a wiki preserves the question and skips the retry"
invoke plan planner keepalive-blocked run-keepalive-blocked
same "$RC" "5"
contains "$root/work/t16c/work/BLOCKED.md" "Need a decision?"
contains "$root/work/t16c/run.json" "Need a decision?"
not_ok grep -qF "retrying the phase once" "$tmp/out"

new_task t16d
label="a blank BLOCKED file still allows a keepalive retry"
invoke plan planner keepalive-blank run-keepalive-blank
same "$RC" "0"
same "$(cat "$root/work/t16d/handoff/plan.md")" "second handoff"

new_task t17
label="a manual run without a run id gets a safe snapshot name"
invoke plan planner ok
same "$RC" "0"
manual=$(find "$root/work/t17/artifacts" -mindepth 2 -maxdepth 2 -name wiki.md | head -n 1)
not_ok test -z "$manual"
same "$(cat "$manual")" "facts plan"
label="a manual snapshot name is manual-<stamp>-<pid>"
case "$(basename "$(dirname "$manual")")" in
  manual-*) pass=$((pass + 1)) ;;
  *) fail=$((fail + 1)); printf 'FAIL %s\n' "$label" ;;
esac

new_task t18
label="a symlinked artifacts directory is refused"
mkdir -p "$tmp/outside"
ln -s "$tmp/outside" "$root/work/t18/artifacts"
invoke plan planner ok run-artifacts-link
same "$RC" "6"
contains "$root/work/t18/run.json" "no wiki snapshot"
not_ok test -e "$tmp/outside/run-artifacts-link/wiki.md"

new_task t19
label="a pre-existing symlink at the snapshot path is refused"
mkdir -p "$root/work/t19/artifacts" "$tmp/outside2"
ln -s "$tmp/outside2" "$root/work/t19/artifacts/run-path-link"
invoke plan planner ok run-path-link
same "$RC" "6"
contains "$root/work/t19/run.json" "no wiki snapshot"
not_ok test -e "$tmp/outside2/wiki.md"

new_task t20
label="integrate demands its wiki even when no code changed"
invoke integrate integrator ok run-integrate
same "$RC" "0"
contains "$root/brief-integrate" "Write work/wiki.md even when no code changed"
contains "$root/work/t20/run.json" '"state": "done"'
same "$(cat "$root/work/t20/artifacts/run-integrate/wiki.md")" "facts integrate"

new_task tlink
label="a symlinked task dir is refused without touching its target"
rm -rf "$root/work/tlink"
mkdir -p "$tmp/outside-task"/clone "$tmp/outside-task"/work "$tmp/outside-task"/sessions \
  "$tmp/outside-task"/tmp "$tmp/outside-task"/handoff
ln -s "$tmp/outside-task" "$root/work/tlink"
invoke plan planner ok run-task-link
same "$RC" "2"
contains "$tmp/out" "symlink"
not_ok test -e "$tmp/outside-task/run.json"
not_ok test -e "$tmp/outside-task/artifacts/run-task-link/wiki.md"

new_task t21
label="a symlinked work dir is refused instead of following it"
rm -rf "$root/work/t21/work"
mkdir -p "$tmp/outside-work"
ln -s "$tmp/outside-work" "$root/work/t21/work"
invoke plan planner ok run-work-link
same "$RC" "2"
contains "$tmp/out" "symlink"
not_ok test -e "$root/work/t21/run.json"
not_ok test -e "$tmp/outside-work/wiki.md"

new_task t22
label="a symlinked sessions dir is refused instead of following it"
rm -rf "$root/work/t22/sessions"
mkdir -p "$tmp/outside-sessions"
ln -s "$tmp/outside-sessions" "$root/work/t22/sessions"
invoke plan planner ok run-sessions-link
same "$RC" "2"
contains "$tmp/out" "symlink"
not_ok test -e "$root/work/t22/run.json"
not_ok test -e "$tmp/outside-sessions/run-sessions-link/wiki.md"

new_task t23
label="a symlinked tmp dir is refused instead of following it"
rm -rf "$root/work/t23/tmp"
mkdir -p "$tmp/outside-tmp"
ln -s "$tmp/outside-tmp" "$root/work/t23/tmp"
invoke plan planner ok run-tmp-link
same "$RC" "2"
contains "$tmp/out" "symlink"
not_ok test -e "$root/work/t23/run.json"
not_ok test -e "$tmp/outside-tmp/run-tmp-link/wiki.md"

new_task t24
label="a symlinked handoff parent dir is refused instead of following it"
rm -rf "$root/work/t24/handoff"
mkdir -p "$tmp/outside-handoff"
ln -s "$tmp/outside-handoff" "$root/work/t24/handoff"
invoke plan planner ok run-handoff-link
same "$RC" "2"
contains "$tmp/out" "symlink"
not_ok test -e "$root/work/t24/run.json"
not_ok test -e "$tmp/outside-handoff/plan.md"

new_task t25
label="a symlinked BLOCKED file is ignored and never quoted"
invoke plan planner symlink-blocked run-blocked-link
same "$RC" "0"
contains "$root/work/t25/run.json" '"state": "done"'
not_ok grep -q TOPSECRET "$root/work/t25/run.json"
same "$(cat "$root/work/t25/artifacts/run-blocked-link/wiki.md")" "facts plan"

printf 'ok %d, failed %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
