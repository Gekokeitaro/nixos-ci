# Task phase documents shared by pi-run and the shell regression test.

task_doc_ok() {
  local path=$1
  [ -f "$path" ] && [ ! -L "$path" ] && LC_ALL=C grep -q '[^[:space:]]' "$path" 2>/dev/null
}

task_requires_wiki() {
  case "$1" in
    plan|implement|review|integrate|supervise) return 0;;
    *) return 1;;
  esac
}

# Both documents a finished phase must leave; curate has no wiki.
task_docs_ok() {
  local phase=$1 task_dir=$2 handoff=$3
  task_doc_ok "$task_dir/$handoff" &&
    { ! task_requires_wiki "$phase" || task_doc_ok "$task_dir/work/wiki.md"; }
}

task_reset() {
  local task_dir=$1 handoff=$2
  find "$task_dir/work" -mindepth 1 -delete
  rm -f "$task_dir/$handoff"
}

# An unflushed turn is the Gemma shape: one turn runs to the output cap and the phase cap cuts
# it before pi closes the turn, so the session holds only the events before it. The signal is a
# wall-clock gap on the current attempt's session file: the last closed event is a tool result
# (the model's next turn was open) and the file has not moved for the gap threshold. A session
# that moved recently is ordinary work cut by the cap; a last event that is an answer is not an
# unflushed turn at all. TASK_UNFLUSHED_GAP_S overrides the 600 s default (the tests shrink it).
task_session_unflushed() {
  local sessions=$1 sid=$2
  local file="$sessions/$sid.jsonl"
  local now mtime gap
  [ -f "$file" ] && [ ! -L "$file" ] || return 1
  tail -n 1 "$file" 2>/dev/null | grep -q '"role":"toolResult"' || return 1
  now=$(date -u +%s)
  mtime=$(stat -c %Y "$file" 2>/dev/null) || return 1
  gap=$(( now - mtime ))
  [ "$gap" -ge "${TASK_UNFLUSHED_GAP_S:-600}" ]
}

# Set TASK_RESULT_STATE, TASK_RESULT_RC and TASK_RESULT_ERROR for one finished attempt.
task_result() {
  local phase=$1 rc=$2 task_dir=$3 handoff=$4 console=$5 sessions=$6 sid=$7
  local doc="$task_dir/$handoff" wiki="$task_dir/work/wiki.md"
  TASK_RESULT_STATE=failed
  TASK_RESULT_RC=$rc
  TASK_RESULT_ERROR=

  if task_doc_ok "$task_dir/work/BLOCKED.md"; then
    TASK_RESULT_ERROR="the phase asks the human: $(head -c 600 "$task_dir/work/BLOCKED.md" | tr '\n' ' ')"
    TASK_RESULT_RC=5
  elif grep -q -e 'Response was truncated' -e 'the model reached its output token limit' "$console" 2>/dev/null; then
    TASK_RESULT_STATE=degenerated
    TASK_RESULT_ERROR="degenerated: pi stopped at its output token limit; the phase is not landable; console $console"
  elif [ "$rc" -eq 0 ]; then
    if ! task_doc_ok "$doc"; then
      TASK_RESULT_ERROR="no handoff: $doc is missing, empty or not a regular file"
      TASK_RESULT_RC=4
    elif task_requires_wiki "$phase" && ! task_doc_ok "$wiki"; then
      TASK_RESULT_ERROR="no wiki: $wiki is missing, empty or not a regular file"
      TASK_RESULT_RC=4
    else
      TASK_RESULT_STATE=done
    fi
  elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
    if task_docs_ok "$phase" "$task_dir" "$handoff"; then
      TASK_RESULT_STATE=done
      TASK_RESULT_RC=0
    elif task_session_unflushed "$sessions" "$sid"; then
      TASK_RESULT_STATE=degenerated
      TASK_RESULT_ERROR="degenerated: unflushed turn — the phase cap cut a turn that left the session silent for ${TASK_UNFLUSHED_GAP_S:-600}s or more; session $sessions/$sid.jsonl; console $console"
    else
      TASK_RESULT_ERROR="the cap closed the phase before its handoff or wiki: documents are missing, empty or not regular files"
    fi
  fi
}

task_prepare_artifacts() {
  local task_dir=$1 artifacts="$1/artifacts"
  [ -d "$task_dir" ] && [ ! -L "$task_dir" ] || return 1
  [ ! -L "$artifacts" ] || return 1
  mkdir -p "$artifacts" || return 1
  [ -d "$artifacts" ] && [ ! -L "$artifacts" ] || return 1
  chmod 0750 "$artifacts" || return 1
}

task_create_snapshot_dir() {
  local dir=$1
  if [ -e "$dir" ] || [ -L "$dir" ]; then
    return 1
  fi
  mkdir "$dir" || return 1
  chmod 0750 "$dir" || return 1
}

# Copy this run's wiki before releasing the lock: the next phase or retry wipes work/.
task_snapshot_wiki() {
  local task_dir=$1 id=$2
  local wiki="$task_dir/work/wiki.md" dir="$task_dir/artifacts/$id"
  local tmp="$dir/.wiki.md.$$"
  [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$ ]] || return 1
  task_doc_ok "$wiki" || return 1
  task_prepare_artifacts "$task_dir" || return 1
  task_create_snapshot_dir "$dir" || return 1
  if ! cp "$wiki" "$tmp" || ! chmod 0640 "$tmp" || ! mv "$tmp" "$dir/wiki.md"; then
    rm -rf "$dir"
    return 1
  fi
}
