#!/usr/bin/env bash
# The n8n workflow checks: both generators, then both code-node harnesses against what they wrote.
# Run from anywhere; the first failure wins.
#
# The JSON the build ships is generated, not committed: this script generates it into a directory
# of its own, exactly as packages/n8n-workflows does, so a stale file left in the tree cannot make
# a check pass. The door, the reconcile and the curator are exported from the instance and stay
# source, so they are copied in beside the generated pair.
#
# Each step prints one line on success and its whole output on failure, so a green run stays
# quiet and a red one shows what broke.
set -euo pipefail

DIR=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

# The three exported templates are source, not artifacts: nothing regenerates them. This
# preflight is the accidental-deletion guard; the build fails too, but with a worse message.
for f in coreapi/core-run.json coreapi/core-reconcile.json coreapi/core-curator.json; do
  if [[ ! -f $DIR/$f ]]; then
    echo "n8n: missing source template $f" >&2
    echo "     it is exported from the live instance, not generated; recover it with:" >&2
    echo "     git log --oneline -- $f   then   git checkout <commit> -- $f" >&2
    exit 1
  fi
done

cp "$DIR/coreapi/core-run.json" "$DIR/coreapi/core-reconcile.json" "$DIR/coreapi/core-curator.json" "$OUT/"

run() {
  local label=$1 log
  shift
  log=$(mktemp)
  if "$@" >"$log" 2>&1; then
    echo "n8n: $label ok"
    rm -f "$log"
  else
    cat "$log"
    rm -f "$log"
    return 1
  fi
}

run "coreapi generated" env N8N_OUT="$OUT" node "$DIR/coreapi/gen-core-workflows.js"
run "benchapi generated" env N8N_OUT="$OUT" node "$DIR/benchapi/gen-bench-workflows.js"
run "coreapi code nodes" env N8N_DIR="$OUT" node "$DIR/coreapi/check-code-nodes.js"
run "benchapi code nodes" env N8N_DIR="$OUT" node "$DIR/benchapi/check-code-nodes.js"
run "run tables" env N8N_OUT="$OUT" node "$DIR/check-run-tables.js"
