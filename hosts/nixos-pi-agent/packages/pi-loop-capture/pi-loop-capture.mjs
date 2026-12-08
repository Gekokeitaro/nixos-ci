#!/usr/bin/env node
// pi-loop-capture — the HOOK_CMD for pi-loop-police on nixos-pi-agent.
//
// loop-police rewrites the session transcript when it recovers, so the log a run
// folder keeps is the post-recovery one and not what the model saw. This hook runs
// at detection time — before the rewrite lands — and does the two things the
// recovery handoff asks for:
//
//   1. appends the detection payload, verbatim, as one JSON line to
//      loop-events.jsonl beside the session file (the payload is metadata only:
//      event, timestamp, model.id, sessionId, sessionFile, cwd, turnIndex,
//      consecutiveLoops, details — never thinking text or tool arguments);
//   2. copies the session file at that instant to
//      <name>.loop-<event>-<timestamp>.jsonl in the same directory.
//
// HOOK_CMD is spawned without a shell with the payload JSON as its last argv, so
// this file is exec'd through its wrapper with "$@" intact. Exit code and output
// are ignored by loop-police; a non-zero exit only shows a one-time warning per
// session, which is the development signal that the capture is failing.
//
// Both destinations sit in the session's own directory, which the run cage
// already binds writable (sessions/), so no extra mount is needed. A null
// sessionFile still logs the event — under the payload's cwd — but has nothing
// to snapshot.
import { appendFileSync, copyFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";

const raw = process.argv.at(-1) ?? "";
let payload;
try {
  payload = JSON.parse(raw);
} catch (err) {
  console.error(`pi-loop-capture: payload is not JSON: ${err.message}`);
  process.exit(1);
}
if (!payload || typeof payload !== "object") {
  console.error("pi-loop-capture: payload is not an object");
  process.exit(1);
}

const sessionFile =
  typeof payload.sessionFile === "string" && payload.sessionFile !== ""
    ? payload.sessionFile
    : null;
const dir = sessionFile ? dirname(sessionFile) : payload.cwd || process.cwd();

try {
  appendFileSync(join(dir, "loop-events.jsonl"), JSON.stringify(payload) + "\n");
} catch (err) {
  console.error(`pi-loop-capture: cannot append loop-events.jsonl in ${dir}: ${err.message}`);
  process.exit(1);
}

if (sessionFile) {
  const stamp = String(payload.timestamp || new Date().toISOString()).replace(
    /[^0-9A-Za-z]+/g,
    "-",
  );
  const event = String(payload.event || "detection").replace(/[^0-9A-Za-z_-]+/g, "-");
  const name = basename(sessionFile).replace(/\.jsonl$/, "");
  const snapshot = join(dir, `${name}.loop-${event}-${stamp}.jsonl`);
  try {
    copyFileSync(sessionFile, snapshot);
  } catch (err) {
    console.error(`pi-loop-capture: cannot snapshot ${sessionFile}: ${err.message}`);
    process.exit(1);
  }
}
