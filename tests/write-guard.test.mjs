// Behaviour suite for the write-guard extension (issue #108).
//
// Drives the real handler: writeGuard(fakePi) captures the `tool_call` handler
// and every case dispatches synthetic events through it, so what is tested is
// the extension as pi loads it, not a re-implementation. The extension imports
// nothing from pi, so this runs under plain `node --test` — the same way CI
// runs it. The SANDBOX_* env is set per test to real mkdtemp dirs and the cwd
// is controlled per test (the battery's shape: cwd === SANDBOX_WORK); env and
// cwd are restored after every test.
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import writeGuard, {
  decide,
} from "../hosts/nixos-pi-agent/packages/pi-write-guard/write-guard.js";

const ENV_KEYS = [
  "SANDBOX_WORK",
  "SANDBOX_SESSIONS",
  "SANDBOX_TMP",
  "SANDBOX_HANDOFF",
];

// The handler the extension registers, ready to dispatch events to.
function captureHandler() {
  const registered = [];
  writeGuard({
    on(eventName, handler) {
      registered.push({ eventName, handler });
    },
  });
  const toolCall = registered.find((r) => r.eventName === "tool_call");
  assert.ok(toolCall, "the extension must register a tool_call handler");
  return toolCall.handler;
}

// A fresh cage: every SANDBOX_* the test names becomes a real directory
// (realpath'd once, so the env value already carries the filesystem's own case
// spelling), the other four are cleared, and the original env/cwd are restored
// when the test ends.
function makeCage(t, keys) {
  const savedEnv = ENV_KEYS.map((k) => [k, process.env[k]]);
  const savedCwd = process.cwd();
  t.after(() => {
    for (const [k, v] of savedEnv) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
    process.chdir(savedCwd);
  });
  for (const k of ENV_KEYS) delete process.env[k];
  const dirs = {};
  for (const key of keys) {
    dirs[key] = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "wg-")));
    process.env[key] = dirs[key];
  }
  return dirs;
}

// Collects console.warn lines for the duration of one test.
function spyWarn(t) {
  const lines = [];
  const original = console.warn;
  console.warn = (...args) => lines.push(args.join(" "));
  t.after(() => {
    console.warn = original;
  });
  return lines;
}

test("write inside SANDBOX_WORK with a relative path is allowed", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK", "SANDBOX_TMP"]);
  process.chdir(dirs.SANDBOX_WORK);
  const warn = spyWarn(t);
  const handler = captureHandler();
  const result = handler({ toolName: "write", input: { path: "notes.md" } });
  assert.equal(result, undefined);
  assert.deepEqual(warn, []);
});

test("write inside SANDBOX_WORK with an absolute path is allowed", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  const warn = spyWarn(t);
  const handler = captureHandler();
  const result = handler({
    toolName: "write",
    input: { path: path.join(dirs.SANDBOX_WORK, "out", "notes.md") },
  });
  assert.equal(result, undefined);
  assert.deepEqual(warn, []);
});

test("write inside SANDBOX_TMP is allowed", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK", "SANDBOX_TMP"]);
  const handler = captureHandler();
  const result = handler({
    toolName: "write",
    input: { path: path.join(dirs.SANDBOX_TMP, "scratch.txt") },
  });
  assert.equal(result, undefined);
});

test("write inside SANDBOX_HANDOFF is allowed", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK", "SANDBOX_HANDOFF"]);
  const handler = captureHandler();
  const result = handler({
    toolName: "write",
    input: { path: path.join(dirs.SANDBOX_HANDOFF, "implement.md") },
  });
  assert.equal(result, undefined);
});

test("write to /etc/passwd is blocked with a legible reason", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK", "SANDBOX_TMP"]);
  const warn = spyWarn(t);
  const handler = captureHandler();
  const event = { toolName: "write", input: { path: "/etc/passwd" } };
  const result = handler(event);
  assert.ok(result && result.block === true, "the call must be blocked");
  assert.equal(
    result.terminate,
    undefined,
    "no terminate: the model retries with a legal path",
  );
  assert.match(result.reason, /^pi-write-guard: refusing write to "\/etc\/passwd"/);
  assert.match(result.reason, /SANDBOX_WORK=/);
  assert.match(result.reason, /SANDBOX_TMP=/);
  assert.match(result.reason, /Write under one of them\.$/);
  assert.ok(
    warn.some((line) =>
      line.startsWith("pi-write-guard: blocked write /etc/passwd"),
    ),
    "every refusal reaches the console",
  );
  // decide() is the pure seam behind the handler: same verdict.
  assert.deepEqual(decide(event), result);
});

test("write to ../../etc/passwd from work is blocked", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  process.chdir(dirs.SANDBOX_WORK);
  const handler = captureHandler();
  const result = handler({
    toolName: "write",
    input: { path: path.join("..", "..", "etc", "passwd") },
  });
  assert.ok(result && result.block === true);
  assert.match(result.reason, /refusing write to/);
});

test("write through a symlink inside work pointing outside is blocked", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  process.chdir(dirs.SANDBOX_WORK);
  const handler = captureHandler();
  const outside = fs.realpathSync(
    fs.mkdtempSync(path.join(os.tmpdir(), "wg-outside-")),
  );
  const link = path.join(dirs.SANDBOX_WORK, "escape");
  try {
    fs.symlinkSync(outside, link, "dir");
  } catch (err) {
    // Windows refuses symlinks without developer mode or admin rights; the case
    // still runs on Linux CI.
    t.skip(`symlink creation refused on this platform: ${err.message}`);
    return;
  }
  const result = handler({
    toolName: "write",
    input: { path: path.join("escape", "target.txt") },
  });
  assert.ok(result && result.block === true);
  assert.match(result.reason, /symlink/);
});

test("edit inside work is allowed and edit outside is blocked", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  process.chdir(dirs.SANDBOX_WORK);
  const handler = captureHandler();
  assert.equal(
    handler({ toolName: "edit", input: { path: "code.py" } }),
    undefined,
  );
  const blocked = handler({ toolName: "edit", input: { path: "/etc/hosts" } });
  assert.ok(blocked && blocked.block === true);
  assert.match(blocked.reason, /refusing edit to/);
});

test("read and bash tool calls are never touched", (t) => {
  makeCage(t, ["SANDBOX_WORK", "SANDBOX_TMP"]);
  const warn = spyWarn(t);
  const handler = captureHandler();
  assert.equal(
    handler({ toolName: "read", input: { path: "/etc/passwd" } }),
    undefined,
  );
  assert.equal(
    handler({ toolName: "bash", input: { command: "cat /etc/passwd" } }),
    undefined,
  );
  assert.deepEqual(warn, []);
});

test("with no SANDBOX_* env the guard is inert", (t) => {
  makeCage(t, []);
  const warn = spyWarn(t);
  const handler = captureHandler();
  const result = handler({ toolName: "write", input: { path: "/etc/passwd" } });
  assert.equal(result, undefined);
  assert.deepEqual(warn, []);
});

test("a target equal to a root directory itself is blocked", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  const handler = captureHandler();
  const result = handler({
    toolName: "write",
    input: { path: dirs.SANDBOX_WORK },
  });
  assert.ok(result && result.block === true);
});

test("write with a non-string or missing path is allowed (fail-open)", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  process.chdir(dirs.SANDBOX_WORK);
  const handler = captureHandler();
  assert.equal(
    handler({ toolName: "write", input: { path: 42 } }),
    undefined,
  );
  assert.equal(handler({ toolName: "write", input: { path: "" } }), undefined);
  assert.equal(handler({ toolName: "write", input: {} }), undefined);
  assert.equal(handler({ toolName: "write" }), undefined);
});

test("an internal error allows the call and warns", (t) => {
  const dirs = makeCage(t, ["SANDBOX_WORK"]);
  process.chdir(dirs.SANDBOX_WORK);
  const warn = spyWarn(t);
  const handler = captureHandler();
  // A throwing `path` getter makes the decision itself fail; the handler must
  // fail open (the cage is the boundary) and leave a line behind.
  const event = {
    toolName: "write",
    input: new Proxy(
      {},
      {
        get(_target, prop) {
          if (prop === "path") throw new Error("boom");
          return undefined;
        },
      },
    ),
  };
  const result = handler(event);
  assert.equal(result, undefined);
  assert.ok(
    warn.some((line) => line.startsWith("pi-write-guard:")),
    "the failure must be visible on the console",
  );
  assert.ok(warn.some((line) => line.includes("boom")));
});