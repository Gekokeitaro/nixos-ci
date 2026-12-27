// pi-write-guard: the write/edit path-containment extension for caged runs
// (issue #108). It canonicalises every `write`/`edit` target against the
// session cwd and refuses the ones outside the cage's own writable dirs —
// SANDBOX_WORK / SANDBOX_SESSIONS / SANDBOX_TMP / SANDBOX_HANDOFF, which the
// battery's run.sh and `pi-run task` export — as a legible tool-result block
// (no `terminate`, so the model retries with a legal path) plus a
// `pi-write-guard:` line on the run console.
//
// No import from any pi package: the handler reads `event.toolName` directly.
// `isToolCallEventType` is only a type guard, and importing it would make this
// file untestable outside pi — `node --test` drives the real handler as it is.
//
// Fail-open is the policy, on purpose: the cage is the security boundary (pi's
// own security docs state that extensions and trust settings create none), so
// an extension bug must never break a battery. The extension may only ever add
// a refusal, never cause one: any internal error in the decision allows the
// call and leaves a `pi-write-guard:` line behind.
//
// The roots are read from process.env at call time, never at load, so the
// guard can never diverge from the cage's configuration — and with no root set
// (the login user's session, any non-caged context) the extension is inert.

import fs from "node:fs";
import path from "node:path";

const TAG = "pi-write-guard";

// Only these two tools carry a filesystem target the model chooses freely;
// everything else (`read`, `bash`, …) passes through untouched.
const GUARDED_TOOLS = new Set(["write", "edit"]);

// The cage's own writable dirs, in the order the battery and `pi-run task`
// export them. Each is included when set and non-empty.
const ROOT_ENV_VARS = [
  "SANDBOX_WORK",
  "SANDBOX_SESSIONS",
  "SANDBOX_TMP",
  "SANDBOX_HANDOFF",
];

// Windows paths are case-insensitive and the two sides of the comparison can
// differ in case (the env var's spelling versus the filesystem's own); compare
// lowercased there, verbatim on POSIX where case is significant.
const CASE_FOLD =
  process.platform === "win32" ? (s) => s.toLowerCase() : (s) => s;

function isUnder(target, rootPath) {
  return CASE_FOLD(target).startsWith(CASE_FOLD(rootPath) + path.sep);
}

function isUnderAny(target, roots) {
  return roots.some((root) => isUnder(target, root.path));
}

function isEqualToAny(target, roots) {
  return roots.some((root) => CASE_FOLD(target) === CASE_FOLD(root.path));
}

// The writable roots the cage exports, realpath'd once per call. A root that
// cannot be realpath'd should not happen — the cage mkdir -p's them before pi
// starts — so the fallback is the resolved path and the guard still contains
// against what the env names.
export function allowRoots(env) {
  const roots = [];
  for (const name of ROOT_ENV_VARS) {
    const value = env[name];
    if (typeof value !== "string" || value.length === 0) continue;
    let real;
    try {
      real = fs.realpathSync(value);
    } catch {
      real = path.resolve(value);
    }
    roots.push({ name, path: real });
  }
  return roots;
}

// The longest existing ancestor of `target`: the walk stops at the first path
// that exists (symlinks included — existsSync follows them, and the realpath
// below is what exposes an escape). A filesystem root always exists, so the
// walk terminates.
function longestExistingAncestor(target) {
  let cur = target;
  while (!fs.existsSync(cur)) {
    const parent = path.dirname(cur);
    if (parent === cur) break;
    cur = parent;
  }
  return cur;
}

// Is this a write/edit event at all? Everything else passes through untouched.
function isGuarded(event) {
  return Boolean(event) && GUARDED_TOOLS.has(event.toolName);
}

// The path the model chose, or undefined when the event carries no usable
// target: a non-string or empty path fails open, and pi validates arguments
// before `tool_call` fires anyway.
function usablePath(raw) {
  return typeof raw === "string" && raw.length > 0 ? raw : undefined;
}

function guardedPath(event) {
  if (!isGuarded(event)) return undefined;
  const input = event.input; // a hostile getter may throw; the handler fails open
  if (!input || typeof input !== "object") return undefined;
  return usablePath(input.path);
}

// The refusal the model sees: it names the tool, the refused path and every
// writable root, so the retry can aim at a legal target.
function refuse(event, raw, roots, detail) {
  const listed = roots.map((root) => `${root.name}=${root.path}`).join(", ");
  return {
    block: true,
    reason:
      `${TAG}: refusing ${event.toolName} to "${raw}": ${detail} ` +
      `(${listed}). Write under one of them.`,
  };
}

// Lexically inside a root: still check that no symlink below the root escapes
// it. A direct child of a root needs no realpath — there is no intermediate
// link that could point elsewhere.
function symlinkSafe(event, raw, roots, target) {
  const ancestor = longestExistingAncestor(target);
  if (isEqualToAny(ancestor, roots)) return undefined;
  let real;
  try {
    real = fs.realpathSync(ancestor);
  } catch {
    return undefined; // unresolvable: fail open, the cage's mounts are the boundary
  }
  if (!isUnderAny(real, roots)) {
    return refuse(event, raw, roots, "outside the run's writable dirs through a symlinked path");
  }
  return undefined;
}

function contained(event, raw, roots, opts) {
  const target = path.resolve(opts.cwd || process.cwd(), raw);
  if (!isUnderAny(target, roots)) {
    return refuse(event, raw, roots, "outside the run's writable dirs");
  }
  return symlinkSafe(event, raw, roots, target);
}

// The public decision: undefined allows the call, { block, reason } refuses it.
// Pure — the console warning lives in the handler, so tests can drive this
// seam without capturing stderr. `opts` exists for tests: { env, cwd }.
export function decide(event, opts = {}) {
  const raw = guardedPath(event);
  if (raw === undefined) return undefined;
  const roots = allowRoots(opts.env || process.env);
  if (roots.length === 0) return undefined; // no cage env: inert
  return contained(event, raw, roots, opts);
}

export default function (pi) {
  pi.on("tool_call", (event) => {
    let verdict;
    try {
      verdict = decide(event);
    } catch (err) {
      // Fail open: an extension bug must never break a battery (header).
      const message = err && err.message ? err.message : String(err);
      console.warn(`${TAG}: internal error, allowing the call: ${message}`);
      return undefined;
    }
    if (!verdict) return undefined;
    let shown;
    try {
      shown = event.input.path;
    } catch {
      shown = "<unreadable>";
    }
    console.warn(`${TAG}: blocked ${event.toolName} ${shown}`);
    return verdict;
  });
}