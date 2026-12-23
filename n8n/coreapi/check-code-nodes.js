// Local harness: runs the core workflow's Code nodes with fake $ / $input.
// The JSON comes from N8N_DIR when set (the build's artifact dir), else from beside this file.
const fs = require("fs");
const path = require("path");
const DIR = process.env.N8N_DIR || __dirname;
const w = require(path.join(DIR, "coreapi.json"));
const fw = require(path.join(DIR, "core-run.json"));
const rc = require(path.join(DIR, "core-reconcile.json"));
const cu = require(path.join(DIR, "core-curator.json"));

const node = (name, workflow = w) => workflow.nodes.find((n) => n.name === name).parameters.jsCode;

function run(code, { input = [], nodes = {} }) {
  const $input = { first: () => input[0], all: () => input };
  const toItem = (v) => (v && v.json !== undefined ? v : { json: v });
  const $ = (name) => {
    const v = nodes[name];
    if (v === undefined) throw new Error("no node " + name);
    const arr = (Array.isArray(v) ? v : [v]).map(toItem);
    return { first: () => arr[0], item: arr[0], all: () => arr };
  };
  return new Function("$input", "$", "$json", code)($input, $, input.length ? input[0].json : undefined);
}

let fail = 0;
const ok = (label, cond, extra = "") => {
  console.log((cond ? "ok   " : "FAIL ") + label + (cond ? "" : " " + extra));
  if (!cond) fail++;
};

// 1. The run body: client id and note are required, the rest is optional and typed.
const solicitud = (form) => run(node("Correr · solicitud"), {
  input: [], nodes: { "Correr · paso": form },
})[0].json;
const core = solicitud({ "client id": "llamacpp/Model B", note: "baseline", tests: "t07", k: "1" });
ok("run body names the stage", core.stage === "core");
ok("run keeps the client id and the note", core.knobs.client_id === "llamacpp/Model B" && core.knobs.note === "baseline");
ok("run passes tests and k", core.knobs.tests === "t07" && core.knobs.k === 1);
ok("run leaves the absent knobs out", !("timeout" in core.knobs));
ok("run passes a timeout when given", solicitud({ "client id": "x", note: "n", "timeout (s)": "900" }).knobs.timeout === 900);
let threw = false;
try { solicitud({ note: "n" }); } catch { threw = true; }
ok("run refuses no client id", threw);
threw = false;
try { solicitud({ "client id": "x" }); } catch { threw = true; }
ok("run refuses no note", threw);
threw = false;
try { solicitud({ "client id": "x", note: "n", k: "4" }); } catch { threw = true; }
ok("run refuses k outside 1..3", threw);
threw = false;
try { solicitud({ "client id": "x", note: "n", "timeout (s)": "0" }); } catch { threw = true; }
ok("run refuses a zero timeout", threw);

// HTTP Request 4.5 only exposes Complete Expression for the "other" option.
const logPage = w.nodes.find((n) => n.name === "Correr · log").parameters.options.pagination.pagination;
const offsets = logPage.parameters.parameters;
ok("log updates the offset query parameter", logPage.paginationMode === "updateAParameterInEachRequest" &&
  offsets.length === 1 && offsets[0].type === "qs" && offsets[0].name === "offset");
ok("log enables the completion expression", logPage.paginationCompleteWhen === "other");
const pageExpr = (expr) => new Function("$pageCount", "$response", `return (${expr.match(/^=\{\{(.+)\}\}$/)[1]});`);
const offset = pageExpr(offsets[0].value);
const complete = pageExpr(logPage.completeExpression);
ok("log starts at zero before any response", offset(0, {}) === 0);
ok("log follows the server cursor", offset(1, { body: { next: 317 } }) === 317);
ok("log stops at EOF", complete(1, { body: { eof: true } }) === true);
ok("log continues without a boolean EOF", [false, undefined, "true"].every(
  (eof) => complete(1, { body: { eof } }) === false));

// 2. The row: role and model come out of the client id, counts out of the result.
const result = { ok: 12, fail: 3, timeout: 1, err_api: 2, err_eval: 0, abort: 0, rows: 18 };
const runJson = {
  id: "20261210T080000Z-abcdef", stage: "core", state: "done", created: "2026-12-10T08:00:00Z",
  duration_s: 4200, verdict: "CORE: 12 OK / 3 FAIL / 1 TIMEOUT of 18", result,
  slug: "Qwen3-9B__G-20261210-0800", log_bytes: 5000,
};
const rowOf = (cid) => run(node("Correr · fila"), {
  input: [{ json: { text: "line one\n" } }, { json: { text: "CORE: 12 OK\n" } }],
  nodes: {
    "Correr · estado": runJson,
    "Correr · solicitud": { stage: "core", knobs: { client_id: cid, note: "n" } },
  },
})[0].json;
const row = rowOf("llamacpp/Model B:reviewer");
ok("row splits the role", row.role === "reviewer", row.role);
ok("row splits the model", row.model_id === "llamacpp/Model B", row.model_id);
ok("row keeps the counts", row.ok === 12 && row.err_api === 2 && row.rows === 18);
ok("zero counts and duration stay numeric", row.err_eval === 0 && row.abort === 0 && row.duration_s === 4200);
const failedRow = run(node("Correr · fila"), {
  input: [{ json: { text: "failed" } }],
  nodes: {
    "Correr · estado": { ...runJson, state: "failed", result: null, verdict: null, error: "gateway", duration_s: 0 },
    "Correr · solicitud": { stage: "core", knobs: { client_id: "x", note: "n" } },
  },
})[0].json;
ok("missing counts stay null in numeric columns", Object.keys(result).every(key => failedRow[key] === null));
ok("failure keeps error and zero duration", failedRow.verdict === "gateway" && failedRow.duration_s === 0);
ok("row is styled", row.html.includes("<style>") && row.html.includes('class="chip done"'));
ok("row names the counts on the page", row.html.includes("OK 12") && row.html.includes("ERR_API 2"));
ok("row has no log column", !("log" in row));
ok("a bare id is the base role", rowOf("llamacpp/Model B").role === "base");

// 3. Observe: list, parse, page.
const runs = [
  { id: "20261210T080000Z-abcdef", stage: "core", state: "running", slug: "s1", created: "2026-12-10T08:00:00Z" },
  { id: "20261209T080000Z-000001", stage: "core", state: "done", slug: "s2", created: "2026-12-09T08:00:00Z" },
];
const opciones = run(node("Estado · opciones"), { input: [{ json: { runs } }] })[0].json;
const fields = JSON.parse(opciones.fieldsJson);
ok("observe lists the runs newest first", fields[0].fieldOptions.values[0].option.startsWith(runs[1].id));
ok("observe names stage and state", fields[0].fieldOptions.values.some((v) => v.option.includes("core running")));
threw = false;
try { run(node("Estado · opciones"), { input: [{ json: { runs: [] } }] }); } catch { threw = true; }
ok("observe says so when the store is empty", threw);
const criterio = run(node("Estado · criterio"), {
  input: [{ json: { "Ejecución (id — etapa estado)": runs[0].id + " — core running" } }],
  nodes: {
    "Estado · formulario": { "Ejecución (id — etapa estado)": runs[0].id + " — core running" },
    "Estado · opciones": { runs },
  },
})[0].json;
ok("observe parses the run id back", criterio.run_id === runs[0].id);
const estadoPage = run(node("Estado · página"), {
  input: [{ json: { text: "test t01 ... OK\n", next: 20, eof: false } }],
  nodes: { "Estado · run": Object.assign({}, runJson, { state: "running", verdict: null }) },
})[0].json;
ok("observe shows the live log tail", estadoPage.html.includes("test t01 ... OK"));
ok("observe says a run is still in progress", estadoPage.html.includes("en curso"));
ok("observe shows the counts", estadoPage.html.includes("OK 12"));

// 4. The report: best per role, ranking, the denominator, the publishable flag, the role filter.
const crow = (role, model, okn, rowsn, errApi = 0, errEval = 0, runId = "r") => ({
  json: {
    run_id: runId, stage: "core", client_id: model, role, model_id: model, state: "done",
    ok: okn, fail: 0, timeout: 0, err_api: errApi, err_eval: errEval, abort: 0, rows: rowsn,
    verdict: "v", duration_s: 60, slug: "s", created: "2026-12-10T08:00:00Z",
  },
});
const page = (rowsIn, role = "") => run(node("Informe · página"), {
  input: rowsIn,
  nodes: { "Informe · criterio": { role } },
})[0].json;
const mixed = page([
  crow("reviewer", "Model A", 9, 10, 0, 0, "r1"),
  crow("reviewer", "Model A", 8, 10, 0, 0, "r2"),
  crow("reviewer", "Model B", 10, 10, 0, 0, "r3"),
  crow("reviewer", "Model B", 10, 10, 0, 0, "r4"),
  crow("reviewer", "Model B", 10, 10, 0, 0, "r5"),
  crow("planner", "Model A", 5, 10, 0, 0, "r6"),
  crow("planner", "Model C", 0, 10, 10, 0, "r7"),
]);
ok("report lists the roles", mixed.html.includes("reviewer") && mixed.html.includes("planner"));
const revTable = mixed.html.slice(mixed.html.lastIndexOf(">reviewer<"));
ok("report ranks by p_hat", revTable.indexOf("Model B") >= 0 && revTable.indexOf("Model B") < revTable.indexOf("Model A"));
ok("report marks a 3-run cell publishable", mixed.html.includes("publicable"));
ok("a cell under 3 runs is marked not publishable", mixed.html.includes("no publicable"));
ok("a cell whose rows are all ERR_API is not ranked", !mixed.html.includes("Model C"));
const apiOnly = page([crow("planner", "Ghost", 0, 10, 10, 0, "r8")]);
ok("a cell that measured nothing is not ranked", apiOnly.html.includes("sin medidas"));
ok("a role filter narrows the page", page([crow("reviewer", "Model A", 9, 10), crow("planner", "Model B", 9, 10)], "planner").html.includes("Model B"));
ok("filtered-out roles do not appear", !page([crow("reviewer", "Model A", 9, 10), crow("planner", "Model B", 9, 10)], "planner").html.includes(">reviewer<"));
ok("the empty table is said, not invented", page([]).html.includes("La tabla core_runs está vacía"));

// 5. Evento: the delivery decides which phase starts, on which model, and from which comment.
const ROLES = [
  { role: "planner", primary: "llamacpp/Unsloth Qwen3.6 35B A3B REAP 48 v2", alternate: "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL" },
  { role: "implementer", primary: "llamacpp/Unsloth Qwen3.6 35B A3B REAP 48 v2", alternate: "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL" },
  { role: "reviewer", primary: "llamacpp/Unsloth Qwen3.6 35B A3B REAP 48 v2", alternate: "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL" },
  { role: "integrator", primary: "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL", alternate: "llamacpp/Unsloth Qwen3.6 35B A3B REAP 48 v2" },
  { role: "supervisor", primary: "llamacpp/Unsloth Qwen3.6 35B A3B REAP 48 v2", alternate: "llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL" },
];
const PLAN_MODEL = ROLES[0].primary + ":planner";
const IMPL_MODEL = ROLES[1].primary + ":implementer";
const evento = (type, body, rows = ROLES) => run(node("Evento", fw), {
  input: [],
  nodes: { "Forgejo webhook": { headers: { "x-forgejo-event-type": type }, body }, Roles: rows },
})[0].json;
const labels = (names) => names.map((name) => ({ name }));
const issueOf = (names, state = "open", number = 7) => ({ number, state, labels: labels(names) });
const labelEvent = (names, { state = "open", number = 7, changed } = {}) => ({
  action: "labeled", label: { name: changed || names[0] }, repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" }, issue: issueOf(names, state, number),
});
const prEvent = (names) => ({
  action: "labeled", label: { name: names[0] }, repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
  pull_request: { number: 9, state: "open", labels: labels(names), head: { ref: "task/issue-7-plan" } },
});
const commentOn = (names, { action = "created", login = "someone", state = "open", number = 7, body = "+1" } = {}) => ({
  action, repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" }, issue: issueOf(names, state, number),
  comment: { id: 4242, body, user: { login } }, sender: { login },
});

const approvedIssue = evento("issues", labelEvent(["pi:approved"]));
ok("an approved issue starts implement", approvedIssue.decision === "run" && approvedIssue.phase === "implement" && approvedIssue.role === "implementer", JSON.stringify(approvedIssue));
ok("an approved issue runs the implementer variant", approvedIssue.model === IMPL_MODEL, approvedIssue.model);
ok("an approved issue takes the issue number as the task", approvedIssue.task === "7" && approvedIssue.body.knobs.task === "7" && approvedIssue.body.knobs.issue === 7);
ok("an approved issue sends the implement phase", approvedIssue.body.stage === "task" && approvedIssue.body.knobs.phase === "implement" && approvedIssue.body.knobs.role === "implementer" && approvedIssue.body.knobs.client_id === IMPL_MODEL);
ok("an approved issue is capped at 1800 s", approvedIssue.body.knobs.timeout === 1800, JSON.stringify(approvedIssue.body));
// A real Forgejo label change arrives as action "label_updated" with no `label` object, so the delta
// is empty and only the set can decide. Without this the human's approval is dropped in silence.
ok("an approval delivered without a label delta still starts", (() => {
  const d = evento("issues", {
    action: "label_updated",
    repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    issue: { number: 7, state: "open", labels: [{ name: "pi:approved" }] },
  });
  return d.decision === "run" && d.task === "7";
})());
ok("a cancel delivered without a label delta still cancels", (() => {
  const d = evento("issues", {
    action: "label_updated",
    repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    issue: { number: 7, state: "open", labels: [{ name: "pi:plan" }, { name: "pi:cancel" }] },
  });
  return d.decision === "cancel";
})());
const approvedPr = evento("pull_request", prEvent(["pi:approved"]));
ok("an approved pull request is approved, not launched", approvedPr.decision === "approved" && approvedPr.isPull === true, JSON.stringify(approvedPr));
ok("needs-human outranks approved", evento("issues", labelEvent(["pi:approved", "pi:needs-human"])).decision === "needs-human");
ok("needs-human outranks a plan comment", evento("issue_comment", commentOn(["pi:plan", "pi:needs-human"])).decision === "needs-human");

// `number` reaches a shell as `-n <number>`, so it is part of the boundary, not a detail: a payload
// that sends text there is not an issue number. The door refuses it whatever the delivery is, and a
// later node may then interpolate it without its own check.
ok("a non-integer issue number is refused", (() => {
  const d = evento("issues", labelEvent(["pi:approved"], { number: "7; touch /tmp/pwned" }));
  return d.decision === "needs-human" && /number/.test(d.reason);
})());
ok("a non-integer pull request number is refused", (() => {
  const base = prEvent(["pi:approved"]);
  const d = evento("pull_request", Object.assign({}, base, {
    pull_request: Object.assign({}, base.pull_request, { number: "9; touch /tmp/pwned", head: { ref: "task/7" } }),
  }));
  return d.decision === "needs-human" && /number/.test(d.reason);
})());
ok("an integer number survives the check", (() => {
  const d = evento("issues", labelEvent(["pi:approved"], { number: 7 }));
  return d.decision === "run" && d.number === 7;
})());

const plan = evento("issue_comment", commentOn(["pi:plan"]));
ok("a plan comment starts the plan phase", plan.decision === "plan" && plan.phase === "plan" && plan.role === "planner", JSON.stringify(plan));
ok("a plan comment runs the planner variant", plan.model === PLAN_MODEL, plan.model);
ok("a plan comment exposes the comment id", plan.comment_id === 4242, String(plan.comment_id));
ok("a plan comment sends the plan stage", plan.body && plan.body.stage === "task" && plan.body.knobs.phase === "plan" && plan.body.knobs.role === "planner" && plan.body.knobs.client_id === PLAN_MODEL && plan.body.knobs.issue === 7 && plan.body.knobs.task === "7" && plan.body.knobs.timeout === 1800, JSON.stringify(plan.body));
ok("a delivery without a comment exposes no comment id", approvedIssue.comment_id === null, String(approvedIssue.comment_id));
ok("pi-bot's own comment starts nothing", evento("issue_comment", commentOn(["pi:plan"], { login: "pi-bot" })).decision === "ignore");
ok("an edited comment starts nothing", evento("issue_comment", commentOn(["pi:plan"], { action: "edited" })).decision === "ignore");
ok("a comment on a closed issue starts nothing", evento("issue_comment", commentOn(["pi:plan"], { state: "closed" })).decision === "ignore");
ok("an approved label on a closed issue starts nothing", evento("issues", labelEvent(["pi:approved"], { state: "closed" })).decision === "ignore");
const both = evento("issue_comment", commentOn(["pi:plan", "pi:approved"]));
ok("a comment never starts the build", both.decision === "plan" && both.phase === "plan", JSON.stringify(both));
ok("an approved comment alone starts nothing", evento("issue_comment", commentOn(["pi:approved"])).decision === "ignore");
ok("a comment without pi:plan starts nothing", evento("issue_comment", commentOn([])).decision === "ignore");
ok("pi:cancel stops the factory", evento("issues", labelEvent(["pi:cancel"])).decision === "cancel");
ok("pi:cancel outranks needs-human", evento("issues", labelEvent(["pi:cancel", "pi:needs-human"])).decision === "cancel");
ok("an unrelated label does not rebuild an approved issue", evento("issues", labelEvent(["enhancement", "pi:approved"], { changed: "enhancement" })).decision === "ignore");
ok("removing pi:approved does not approve the issue", evento("issues", {
  action: "unlabeled",
  label: { name: "pi:approved" },
  repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
  issue: { number: 7, state: "open", labels: [] },
}).decision === "ignore");
ok("removing another label with pi:approved still set does not start a build", evento("issues", {
  action: "unlabeled",
  label: { name: "enhancement" },
  repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
  issue: { number: 7, state: "open", labels: [{ name: "pi:approved" }] },
}).decision === "ignore");
ok("an unknown implementer model decides needs-human", evento("issues", labelEvent(["pi:approved"]), [{ role: "implementer", primary: "llamacpp/Nope" }]).decision === "needs-human");
ok("a missing implementer row decides needs-human", evento("issues", labelEvent(["pi:approved"]), []).decision === "needs-human");
ok("a missing planner row decides needs-human", evento("issue_comment", commentOn(["pi:plan"]), []).decision === "needs-human");
{
  const payload = (repo) => ({
    action: "labeled",
    repository: Object.assign({ full_name: "pablo/x", clone_url: "http://h/pablo/x.git" }, repo),
    issue: issueOf(["pi:approved"], "open", 7),
  });
  ok("a clone url with a quote decides needs-human", evento("issues", payload({ clone_url: "http://h/x'; rm -rf /; echo '" })).decision === "needs-human");
  ok("a repo with a shell metacharacter decides needs-human", evento("issues", payload({ full_name: "pablo/x; id" })).decision === "needs-human");
}
{
  const mergedPr = (extra) => ({
    action: "closed",
    repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    pull_request: Object.assign({ number: 9, state: "closed", labels: [], head: { ref: "task/7" }, body: "Closes #7" }, extra),
  });
  ok("a merged PR starts the cleanup", evento("pull_request", mergedPr({ merged: true })).decision === "merged");
  ok("has_merged also starts the cleanup", evento("pull_request", mergedPr({ has_merged: true })).decision === "merged");
  ok("merged_at also starts the cleanup", evento("pull_request", mergedPr({ merged: false, merged_at: "2026-12-11T00:00:00Z" })).decision === "merged");
}

// 5b. The review and integrate bodies read the role table; a missing row used to run the reference
// 9B. Each body refuses instead.
for (const [name, role] of [["Cuerpo review", "reviewer"], ["Cuerpo integrate", "integrator"]]) {
  const body = (rows) => run(node(name, fw), { input: [], nodes: { Evento: { number: 10, task: "10" }, Roles: rows } })[0].json;
  ok(name + " uses the role row", body([{ role, primary: "M" }]).knobs.client_id === "M:" + role);
  ok(name + " refuses a missing row", (() => { try { body([]); return false; } catch (e) { return String(e.message).includes(role); } })());
}
ok("a mention on a PR asks the supervisor", (() => {
  // A real pull_request_comment carries the PR as `issue` (with pull_request set), not as `pull_request`.
  const p = { action: "created", repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    issue: { number: 12, state: "open", labels: [], body: "Closes #7", pull_request: {} },
    comment: { id: 9, body: "@pi-bot what changed?", user: { login: "pablo" } } };
  const d = evento("pull_request_comment", p);
  return d.decision === "supervise" && d.task === "7" && d.number === 12 && d.role === "supervisor";
})());
ok("a mention without Closes asks nothing", (() => { const p = prEvent([]); p.action = "created"; p.comment = { id: 9, body: "@pi-bot", user: { login: "pablo" } }; p.pull_request.body = ""; p.issue = { number: 12, state: "open", labels: [] }; return evento("pull_request_comment", p).decision === "ignore"; })());
ok("a mention on an issue without pi:plan asks the supervisor", evento("issue_comment", commentOn([], { body: "@pi-bot explain the close" })).decision === "supervise");
// Forgejo can deliver a pull request's comment as `issue_comment`. The task is the issue the PR
// closes; using the PR's own number starts a phase against a tree that has no clone (PR 26,
// 2026-12-12: the factory stopped with "cannot read remote origin of .../work/26").
ok("a PR comment delivered as issue_comment resolves the issue it closes", (() => {
  const d = evento("issue_comment", {
    action: "created",
    repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    issue: { number: 26, state: "open", labels: [], body: "Closes #7", pull_request: {} },
    comment: { id: 9, body: "@pi-bot what is missing?", user: { login: "pablo" } },
  });
  return d.decision === "supervise" && d.task === "7" && d.number === 26;
})());
ok("a PR comment delivered as issue_comment with no Closes starts nothing", (() => {
  const d = evento("issue_comment", {
    action: "created",
    repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" },
    issue: { number: 26, state: "open", labels: [], body: "no link here", pull_request: {} },
    comment: { id: 9, body: "@pi-bot what is missing?", user: { login: "pablo" } },
  });
  return d.decision === "ignore";
})(), "see the decision above");
ok("a mention with pi:plan stays a plan turn", evento("issue_comment", commentOn(["pi:plan"], { body: "@pi-bot plan this" })).decision === "plan");
ok("a comment on a pull request starts nothing", evento("pull_request_comment", { action: "created", repository: { full_name: "pablo/x", clone_url: "http://192.168.18.31:3000/pablo/x.git" }, pull_request: { number: 9, labels: labels(["pi:approved"]), head: { ref: "task/x" } }, comment: { id: 1, body: "+1", user: { login: "someone" } } }).decision === "ignore");

// The workflow needs two more fields to run a plan turn without guessing: the clone URL the
// payload already carries, and the id of pi:plan so the closing turn can remove it.
const planRich = commentOn(["pi:plan"]);
planRich.repository.clone_url = "http://192.168.18.31:3000/pablo/x.git";
planRich.issue.labels = [{ id: 31, name: "pi:plan" }];
const richTurn = evento("issue_comment", planRich);
ok("a plan turn carries the clone url", richTurn.clone_url === "http://192.168.18.31:3000/pablo/x.git", JSON.stringify(richTurn).slice(0, 300));

// The documentation roles moved to Gemma 4 E4B: Evento's catalogue mirror must know it, or every
// plan turn decides needs-human before any run.
const E4B = "llamacpp/Unsloth Gemma 4 E4B IT QAT UD Q4_K_XL";
const e4bPlan = evento("issue_comment", commentOn(["pi:plan"]), [{ role: "planner", primary: E4B, alternate: IMPL_MODEL }]);
ok("an E4B plan turn starts", e4bPlan.decision === "plan" && e4bPlan.model === E4B + ":planner", JSON.stringify(e4bPlan).slice(0, 240));


// 6. The build path: the land's PR from its stdout, and the body each later phase sends.
const land = (stdout) => run(node("PR del land", fw), { input: [{ json: { stdout } }] })[0].json;
ok("the land names its pull request", land("pushed task/7\npull request opened: http://192.168.18.31:3000/pablo/x/pulls/12").pr === 12);
ok("an open pull request is reused", land("pull request already open: http://192.168.18.31:3000/pablo/x/pulls/4").pr === 4);
let landThrew = false;
try { land("nothing here"); } catch { landThrew = true; }
ok("a land with no pull request stops", landThrew);

const cuerpo = (name) => run(node(name, fw), {
  input: [],
  nodes: { Evento: { task: "7", number: 7, comment_id: null }, Roles: ROLES },
})[0].json;
const rev = cuerpo("Cuerpo review");
ok("the review body asks for the reviewer variant", rev.knobs.phase === "review" && rev.knobs.role === "reviewer" && rev.knobs.client_id === ROLES[2].primary + ":reviewer" && rev.knobs.issue === 7, JSON.stringify(rev));
const int = cuerpo("Cuerpo integrate");
ok("the integrate body asks for the integrator variant", int.knobs.phase === "integrate" && int.knobs.role === "integrator" && int.knobs.client_id === ROLES[3].primary + ":integrator", JSON.stringify(int));


// 7. The reconcile branch: a missed event is replayed through the same door.
const ocupado = (input) => run(node("Ocupado", rc), { input })[0].json.busy;
ok("busy while a run is queued or running",
  ocupado([{ json: { state: "running" } }, { json: { state: "done" } }]) === true);
ok("not busy when every run has ended",
  ocupado([{ json: { state: "done" } }, { json: { state: "failed" } }]) === false);
ok("busy reads GET /runs as one item holding the list",
  ocupado([{ json: { runs: [{ state: "queued" }, { state: "done" }] } }]) === true);
ok("busy reads the list handed as a bare array",
  ocupado([{ json: [{ state: "running" }] }]) === true);
ok("nothing running is not busy", ocupado([]) === false);

const reciente = (input) => run(node("Reciente", rc), { input });
const issues = [
  { json: { number: 1, updated_at: "2026-12-10T08:00:00Z" } },
  { json: { number: 3, updated_at: "2026-12-11T09:00:00Z" } },
  { json: { number: 2, updated_at: "2026-12-10T20:00:00Z" } },
];
ok("the newest issue wins", reciente(issues)[0].json.number === 3);
ok("an empty issue list ends the branch", reciente([]).length === 0);
ok("an error body fails the reconcile instead of skipping", (() => { try { reciente([{ json: { message: "boom" } }]); return false; } catch (e) { return String(e.message).includes("boom"); } })());

const sandbox = "WitchyGrunts/pi-factory-sandbox";
for (const workflow of [rc, cu]) {
  const lists = ["Issues pi:plan", "Issues pi:approved"];
  if (workflow === rc) lists.push("PRs cerradas");
  for (const name of lists) {
    const url = workflow.nodes.find((n) => n.name === name).parameters.url;
    ok(`${workflow.name}: ${name} targets the sandbox`, url.includes(`/api/v1/repos/${sandbox}/`), url);
  }
}

const candidateIssue = {
  number: 7,
  repository: { full_name: "WitchyRepo/pi-factory-sandbox" },
  labels: [{ id: 31, name: "pi:plan" }],
};
const candidato = (comments) => run(node("Candidato", rc), { input: comments, nodes: { Reciente: candidateIssue } });
const cand = candidato([
  { json: { id: 10, body: "please plan", user: { login: "alice" } } },
  { json: { id: 11, body: "on it", user: { login: "pi-bot" } } },
])[0].json;
ok("the candidate is the last human comment",
  cand.comment.id === 10 && cand.comment.body === "please plan" && cand.comment.login === "alice", JSON.stringify(cand));
ok("the candidate keeps the issue number", cand.number === 7);
ok("the candidate keeps the labels with their ids", cand.labels[0].id === 31 && cand.labels[0].name === "pi:plan");
ok("the candidate builds the clone url",
  cand.clone_url === "http://192.168.18.31:3000/WitchyRepo/pi-factory-sandbox.git", cand.clone_url);
ok("a thread of bot comments has no candidate",
  candidato([{ json: { id: 11, body: "on it", user: { login: "pi-bot" } } }]).length === 0);
ok("an empty thread has no candidate", candidato([]).length === 0);
ok("an error body in the comment list fails the reconcile", (() => { try { candidato([{ json: { message: "boom" } }]); return false; } catch (e) { return String(e.message).includes("boom"); } })());

// The real chain feeds this node a factory_tasks row (the IF between it and Candidato forwards the
// table's items), so the candidate must come from the node, not from $json. The fixture mirrors that.
const sintetico = run(node("Evento sintético", rc), {
  input: [{ json: { issue: 7, phase: "plan", state: "planned", pr: "" } }],
  nodes: { Candidato: cand },
})[0].json;
ok("the synthetic delivery names the event", sintetico.headers["x-forgejo-event-type"] === "issue_comment");
ok("the synthetic delivery is a created comment", sintetico.body.action === "created");
ok("the synthetic delivery carries the issue and the comment",
  sintetico.body.issue.number === 7 && sintetico.body.comment.id === 10 && sintetico.body.issue.state === "open", JSON.stringify(sintetico));
ok("the synthetic delivery keeps the author", sintetico.body.comment.user.login === "alice");
ok("the synthetic delivery carries the clone url",
  sintetico.body.repository.clone_url === "http://192.168.18.31:3000/WitchyRepo/pi-factory-sandbox.git");
ok("the synthetic delivery carries the labels", sintetico.body.issue.labels[0].id === 31);
ok("a comment without a repo name falls back to the sandbox",
  run(node("Evento sintético", rc), { nodes: { Candidato: { ...cand, repo_name: "" } } })[0].json.body.repository.full_name === sandbox);
const replay = evento(sintetico.headers["x-forgejo-event-type"], sintetico.body);
ok("the replayed delivery decides the same plan turn",
  replay.decision === "plan" && replay.phase === "plan" && replay.comment_id === 10, JSON.stringify(replay));

// 7b. Pass 2: a lost `pi:approved`. The door is replayed as the label delivery it expects, and the
// selector only picks an open approved issue whose newest plan row is `planned` with no build row
// after it — one item, oldest `updated_at` first, and the chain continues when there is none.
const aprobado = (list, rows) => run(node("Aprobado perdido", rc), {
  input: list.map((v) => ({ json: v })),
  nodes: { "Tareas · approved": rows },
});
const openApproved = (number, updated = "2026-12-10T08:00:00Z") => ({
  number, state: "open", updated_at: updated,
  labels: [{ id: 31, name: "pi:approved" }],
  repository: { full_name: "WitchyRepo/pi-factory-sandbox" },
});
const planRow = (over = {}) => Object.assign({ id: 1, issue: 5, phase: "plan", state: "planned" }, over);
const lost = aprobado([openApproved(5)], [planRow()]);
ok("an approval without repository metadata clones the sandbox",
  aprobado([{ ...openApproved(5), repository: undefined }], [planRow()])[0].json.body.repository.clone_url ===
    `http://192.168.18.31:3000/${sandbox}.git`);
ok("a planned approval is replayed once", lost.length === 1 && lost[0].json.found === true, JSON.stringify(lost));
ok("the lost approval names the label delivery",
  lost[0].json.headers["x-forgejo-event-type"] === "issues" && lost[0].json.body.action === "labeled" && lost[0].json.body.label.name === "pi:approved",
  JSON.stringify(lost[0].json.body).slice(0, 200));
ok("the lost approval carries the issue and the clone url",
  lost[0].json.body.issue.number === 5 && lost[0].json.body.issue.state === "open" &&
    lost[0].json.body.repository.clone_url === "http://192.168.18.31:3000/WitchyRepo/pi-factory-sandbox.git",
  JSON.stringify(lost[0].json.body).slice(0, 300));
ok("the lost approval is replayed as the build it missed",
  (() => { const d = evento(lost[0].json.headers["x-forgejo-event-type"], lost[0].json.body); return d.decision === "run" && d.task === "5" && d.phase === "implement"; })());
ok("a build after the plan is not replayed",
  aprobado([openApproved(5)], [planRow(), { id: 2, issue: 5, phase: "build", state: "running" }])[0].json.found === false);
ok("an opinion withdraws the approval",
  aprobado([openApproved(5)], [planRow({ state: "opinion" })])[0].json.found === false);
ok("an issue with no plan row is not replayed", aprobado([openApproved(5)], [])[0].json.found === false);
ok("the oldest approval goes first",
  aprobado([openApproved(5, "2026-12-11T08:00:00Z"), openApproved(6, "2026-12-09T08:00:00Z")],
    [planRow({ id: 1, issue: 5 }), planRow({ id: 2, issue: 6 })])[0].json.body.issue.number === 6);
ok("a pass with nothing to do still emits the item that keeps the chain alive",
  aprobado([], [])[0] && aprobado([], [])[0].json.found === false);
ok("an error body in the approved list fails the pass", (() => {
  try { aprobado([{ message: "boom" }], []); return false; } catch (e) { return String(e.message).includes("boom"); }
})());

// 7c. Pass 3: a merge that happened while the door was off. A closed, merged pull request that
// still carries a pi:* label is replayed as the closed delivery, with the body that names the
// issue, so the door's cleanup and the wiki refresh run.
const perdido = (list) => run(node("Merge perdido", rc), { input: list.map((v) => ({ json: v })) })[0].json;
const closedPr = (number, over = {}) => Object.assign({
  number, state: "closed", merged: true, merged_at: "2026-12-10T08:00:00Z", updated_at: "2026-12-10T08:00:00Z",
  body: "Closes #5", labels: [{ id: 31, name: "pi:approved" }], head: { ref: "task/5" },
  repository: { full_name: "WitchyRepo/pi-factory-sandbox" },
}, over);
const mergeLost = perdido([closedPr(9)]);
ok("a merge without repository metadata clones the sandbox",
  perdido([closedPr(9, { repository: undefined })]).body.repository.clone_url === `http://192.168.18.31:3000/${sandbox}.git`);
ok("a merged pull request with a pi label is replayed", mergeLost.found === true, JSON.stringify(mergeLost));
ok("the lost merge names the closed delivery",
  mergeLost.headers["x-forgejo-event-type"] === "pull_request" && mergeLost.body.action === "closed" && mergeLost.body.pull_request.merged === true,
  JSON.stringify(mergeLost.body).slice(0, 200));
ok("the lost merge carries the number, the body and the head ref",
  mergeLost.body.pull_request.number === 9 && mergeLost.body.pull_request.body === "Closes #5" && mergeLost.body.pull_request.head.ref === "task/5",
  JSON.stringify(mergeLost.body.pull_request));
ok("the lost merge is replayed as the merge it missed",
  (() => { const d = evento(mergeLost.headers["x-forgejo-event-type"], mergeLost.body); return d.decision === "merged" && d.linked_issue === 5 && d.task === "5"; })());
ok("a merged pull request with no pi label is left alone",
  perdido([closedPr(9, { labels: [{ id: 40, name: "enhancement" }] })]).found === false);
ok("a pull request that names its repo under base still gets the clone url",
  perdido([closedPr(9, { repository: undefined, base: { repo: { full_name: "Other/repo" } } })]).body.repository.clone_url === "http://192.168.18.31:3000/Other/repo.git");
ok("a closed pull request that was not merged is left alone",
  perdido([closedPr(9, { merged: false, merged_at: null })]).found === false);
ok("the oldest merge goes first",
  perdido([closedPr(9, { updated_at: "2026-12-11T08:00:00Z" }), closedPr(8, { updated_at: "2026-12-09T08:00:00Z" })]).body.pull_request.number === 8);
ok("an error body in the closed pull request list fails the pass", (() => {
  try { perdido([{ message: "boom" }]); return false; } catch (e) { return String(e.message).includes("boom"); }
})());

// A pull request may answer several issues: the body carries one Closes per issue. The door names
// the first as the task and remembers all of them; the cleanup strips the factory labels from each,
// because a second issue left with pi:approved is a build the reconcile would replay.
const multiEvent = (() => {
  const e = prEvent(["pi:approved"]);
  e.action = "closed";
  e.pull_request.merged = true;
  e.pull_request.body = "Phase implement of task 7.\n\nCloses #7\n\nCloses #8\n";
  return evento("pull_request", e);
})();
ok("a merge that closes two issues names the first as the task",
  multiEvent.decision === "merged" && multiEvent.linked_issue === 7,
  JSON.stringify(multiEvent).slice(0, 200));
ok("a merge remembers every issue it closes",
  Array.isArray(multiEvent.linked_issues) && multiEvent.linked_issues.length === 2 &&
    multiEvent.linked_issues[0] === 7 && multiEvent.linked_issues[1] === 8,
  JSON.stringify(multiEvent.linked_issues));
// A merge can arrive with no Closes line (an edited body, a payload that dropped it). The branch is
// cut from the issue number, so it still names the issue whose labels must not survive the merge.
const branchOnly = (() => {
  const e = prEvent(["pi:approved"]);
  e.action = "closed";
  e.pull_request.merged = true;
  e.pull_request.body = "Phase implement of task 7.";
  e.pull_request.head.ref = "task/7";
  return evento("pull_request", e);
})();
ok("a merge with no Closes falls back to the branch",
  branchOnly.decision === "merged" && branchOnly.linked_issue === 7 &&
    Array.isArray(branchOnly.linked_issues) && branchOnly.linked_issues.length === 1 && branchOnly.linked_issues[0] === 7,
  JSON.stringify({ linked: branchOnly.linked_issue, all: branchOnly.linked_issues }));
const fanOut = run(node("Issues enlazadas", fw), { input: [], nodes: { Evento: multiEvent } });
ok("the cleanup reads one issue per closed issue",
  fanOut.length === 2 && fanOut[0].json.number === 7 && fanOut[1].json.number === 8,
  JSON.stringify(fanOut.map((x) => x.json)));
ok("the label filter keeps the issue its read belongs to",
  String(node("Filtrar pi issue", fw)).includes("$('Issues enlazadas').item"),
  String(node("Filtrar pi issue", fw)).slice(0, 120));
const collapsed = run(node("Cerrar issue", fw), { input: [], nodes: { Evento: multiEvent } });
ok("the wiki refresh runs once after the cleanup",
  collapsed.length === 1 && collapsed[0].json.closed === 2,
  JSON.stringify(collapsed.map((x) => x.json)));

// 7. Structure, so a builder cannot wire a node that does not exist or duplicate an id.
function checkStructure(name, w) {
  const names = new Set(w.nodes.map((n) => n.name));
  ok(name + ": node names are unique", names.size === w.nodes.length);
  const ids = w.nodes.map((n) => n.id);
  ok(name + ": node ids are unique", new Set(ids).size === ids.length);
  const dangling = [];
  for (const [from, v] of Object.entries(w.connections)) {
    if (!names.has(from)) dangling.push("from " + from);
    for (const out of v.main || []) for (const c of out) if (!names.has(c.node)) dangling.push(from + " -> " + c.node);
  }
  ok(name + ": no dangling connections", dangling.length === 0, dangling.join(", "));
  const ifs = w.nodes.filter((n) => n.type === "n8n-nodes-base.if");
  ok(name + ": every IF has two outputs", ifs.every((n) => (w.connections[n.name]?.main || []).length === 2), ifs.filter((n) => (w.connections[n.name]?.main || []).length !== 2).map((n) => n.name).join(", "));
}
checkStructure("door", fw);
checkStructure("reconcile", rc);
checkStructure("curator", cu);
ok("the door arrives inactive by default", fw.active === false);
ok("the reconcile arrives inactive by default", rc.active === false);
ok("the reconcile carries its stable workflow id", rc.id === "wzIeIumuZtjaAtuP");
// Run exported commands with a fake privilege boundary. No SSH, credentials or network.
function simulate(name, { workflow = fw, nodes = {}, json = {}, answer = "yes", failVerb = "" } = {}) {
  const command = workflow.nodes.find(n => n.name === name).parameters.command;
  const data = { Evento: approvedIssue, "PR del land": { pr: 52 }, ...nodes };
  const lookup = key => ({ isExecuted: key in data, first: () => ({ json: data[key] }) });
  const script = command.slice(1).replace(/\{\{(.*?)\}\}/g, (_, expr) =>
    new Function("$", "$execution", "$json", "return (" + expr + ")")(lookup, { id: "1093" }, json))
    .replaceAll("/run/wrappers/bin/sudo", "fake_sudo");
  const input = `
curl() { exit 91; }
fake_sudo() {
  [ "$1" = -n ] || return 92
  shift
  if [ "$1" = -u ] && [ "$2" = pi-land ]; then shift 2; else [ "$2" = prep ] || return 93; fi
  [ "$1" = /run/current-system/sw/bin/pi-land ] || return 94
  shift
  echo "$*" >&2
  [ "$1" != "$FAIL_VERB" ] || return 95
  case "$1" in inspect) printf '%s' "$ANSWER";; notify) cat;; esac
}
${script}\n`;
  return require("node:child_process").spawnSync("bash", ["-s"], {
    input, encoding: "utf8", env: { ...process.env, ANSWER: answer, FAIL_VERB: failVerb },
  });
}
for (const n of fw.nodes.filter(n => n.name.startsWith("Comentar "))) {
  const reply = simulate(n.name);
  ok(n.name + " requires a readable document as pi-land",
    reply.status === 0 && reply.stderr.includes("comment -role ") && simulate(n.name, { failVerb: "comment" }).status !== 0);
}
for (const [name, yes, no] of [["Leer SPEC", "spec", "opinion"], ["Leer work", "yes", "no"]]) {
  ok(name + " distinguishes absence from read failure", simulate(name).stdout.trim() === yes &&
    simulate(name, { answer: "no" }).stdout.trim() === no && simulate(name, { failVerb: "inspect" }).status !== 0);
}
for (const workflow of [fw, cu]) {
  for (const ssh of workflow.nodes.filter(n => n.type.endsWith(".ssh"))) {
    const targets = workflow.connections[ssh.name]?.main.flat() || [];
    const gate = workflow.nodes.find(n => n.name === targets[0]?.node);
    const accepts = json => {
      if (gate?.type.endsWith(".if")) {
        const expr = gate.parameters.conditions.conditions[0].leftValue;
        return new Function("$json", "return (" + expr.slice(3, -2) + ")")(json) === true;
      }
      if (!gate?.parameters.jsCode) return false;
      try { return run(gate.parameters.jsCode, { input: [{ json }] }).length === 1; }
      catch { return false; }
    };
    ok(ssh.name + " only accepts explicit SSH success", targets.length === 1 && accepts({ code: 0 }) &&
      [{}, { code: null }, { code: 1 }, { code: 0, error: "transport" }].every(v => !accepts(v)) &&
      (!ssh.onError || ssh.onError === "stopWorkflow" ||
        (ssh.onError === "continueRegularOutput" && /Detalle /.test(workflow.connections[gate.name]?.main[1]?.[0]?.node))));
  }
}


// 16b. The spec comment carries the marker the later briefs look for. Without -spec the next phase
// reads "the newest comment that begins with Specification" and finds nothing to implement.
{
  const spec = fw.nodes.find((n) => n.name === "Comentar spec");
  ok("door: the spec comment is marked Specification", !!spec && String(spec.parameters.command).includes(" -spec "), "Comentar spec posts without -spec");
}


// 15. The merge cleanup replaces the label set in one PUT: per-label DELETEs stopped the chain as
// soon as a PR carried no pi:* label, which left the issue with pi:approved forever. The filter
// always emits one item, carrying the ids to keep, and an empty kept list still has to reach the
// PUT so the labels are actually cleared.
const filtro = (input) => run(node("Filtrar pi PR", fw), { input });
const cleanupMixed = filtro([{ json: [{ id: 21, name: "enhancement" }, { id: 31, name: "pi:plan" }, { id: 32, name: "pi:approved" }] }]);
ok("the cleanup keeps every non-pi label and one item", cleanupMixed.length === 1 && JSON.stringify(cleanupMixed[0].json) === JSON.stringify({ labels: [21] }), JSON.stringify(cleanupMixed));
const cleanupOnlyPi = filtro([{ json: [{ id: 31, name: "pi:plan" }] }]);
ok("an all-pi label set still yields the PUT", cleanupOnlyPi.length === 1 && JSON.stringify(cleanupOnlyPi[0].json) === JSON.stringify({ labels: [] }), JSON.stringify(cleanupOnlyPi));
const cleanupEmpty = filtro([{ json: {} }]);
ok("an empty body still yields the PUT", cleanupEmpty.length === 1 && JSON.stringify(cleanupEmpty[0].json) === JSON.stringify({ labels: [] }), JSON.stringify(cleanupEmpty));
ok("a failed label read fails the cleanup instead of clearing", (() => { try { filtro([{ json: { message: "boom" } }]); return false; } catch (e) { return String(e.message).includes("boom"); } })());
{
  const put = fw.nodes.find((n) => n.name === "Guardar PR");
  ok("the cleanup replaces labels with a PUT", !!put && put.parameters.method === "PUT" && String(put.parameters.url).endsWith("/labels"), put && put.name);
  const gets = ["Etiquetas PR", "Etiquetas issue"].map((name) => fw.nodes.find((n) => n.name === name));
  ok("the label reads always emit an item", gets.every((g) => g && g.alwaysOutputData === true), gets.filter((g) => !g || g.alwaysOutputData !== true).map((g) => (g ? g.name : "missing")).join(", "));
}


// 15b. The build gate reads the newest plan row: a newer opinion turn withdraws the spec, and a
// build row after the plan means the approval was already consumed (a redelivery must not re-run it).
{
  const ready = (rows) =>
    run(node("Estado plan", fw), {
      input: [],
      nodes: { Evento: { number: 10 }, "Estado build": rows.map((r) => Object.assign({ issue: 10 }, r)) },
    })[0].json.ready;
  ok("a closed plan authorises the build", ready([{ id: 5, phase: "plan", state: "planned" }]) === true);
  ok("a build after the plan consumes the approval", ready([{ id: 5, phase: "plan", state: "planned" }, { id: 6, phase: "build", state: "built" }]) === false);
  ok("a failed build does not consume the approval", ready([{ id: 5, phase: "plan", state: "planned" }, { id: 6, phase: "build", state: "failed" }]) === true);
  ok("a newer opinion withdraws the spec", ready([{ id: 5, phase: "plan", state: "planned" }, { id: 6, phase: "build", state: "failed" }, { id: 7, phase: "plan", state: "opinion" }]) === false);
  ok("a re-closed plan authorises a new build", ready([{ id: 5, phase: "plan", state: "planned" }, { id: 6, phase: "build", state: "failed" }, { id: 7, phase: "plan", state: "planned" }]) === true);
ok("a build still running consumes the approval", ready([{ id: 5, phase: "plan", state: "planned" }, { id: 6, phase: "build", state: "running" }]) === false);
}

// 13. Import rules that bite silently: an HTTP node with no credential gets one assigned (it guessed
// the Forgejo token for coreapi), and an SSH command is an expression only when it starts with '='.
function checkWiring(name, w) {
  const bad = [];
  for (const n of w.nodes) {
    if (n.type === "n8n-nodes-base.httpRequest") {
      const url = String(n.parameters.url || "");
      const id = n.credentials && n.credentials.httpHeaderAuth && n.credentials.httpHeaderAuth.id;
      if (url.includes("192.168.18.24:8097") && id !== "uzzxCTxX2LVhKgVE") bad.push(n.name + ": coreapi needs N8N to CoreAPI");
      if (url.includes("192.168.18.31:3000") && id !== "piforgejoauth0001") bad.push(n.name + ": Forgejo needs Forgejo pi-bot");
    }
    if (n.type === "n8n-nodes-base.ssh") {
      const cmd = String(n.parameters.command || "");
      if (!cmd.startsWith("=")) bad.push(n.name + ": SSH command is not an expression");
    }
  }
  ok(name + ": HTTP credentials match the URL and SSH commands are expressions", bad.length === 0, bad.slice(0, 6).join("; "));
}
checkWiring("door", fw);
checkWiring("reconcile", rc);
checkWiring("curator", cu);


// 11. Every connection entry carries {node, type, index}. n8n drops an entry without `index` on
// import and keeps the nodes, so the canvas looks complete while the chain is broken.
function checkConnectionShape(name, w) {
  const bad = [];
  for (const [from, byType] of Object.entries(w.connections || {})) {
    for (const [type, branches] of Object.entries(byType)) {
      for (const branch of branches || []) {
        for (const c of branch || []) {
          if (!c.node) bad.push(from + ": no node");
          if (c.type === undefined) bad.push(from + " -> " + c.node + ": no type");
          if (c.index === undefined) bad.push(from + " -> " + c.node + ": no index");
        }
      }
    }
  }
  ok(name + ": every connection carries type and index", bad.length === 0, bad.slice(0, 6).join("; "));
}
checkConnectionShape("door", fw);
checkConnectionShape("reconcile", rc);
checkConnectionShape("curator", cu);

// 12. A data table with no rows emits nothing, and n8n skips the whole branch: the plan died at
// `Tareas` with an empty factory_tasks before Prep. `alwaysOutputData` is a NODE property — inside
// `parameters` n8n drops it on import without a word — and every table feeding a branch needs it.
function checkTableFeedsDecision(name, w) {
  const bad = [];
  for (const [from, byType] of Object.entries(w.connections || {})) {
    const node = w.nodes.find((n) => n.name === from);
    if (!node || node.type !== "n8n-nodes-base.dataTable") continue;
    const targets = [];
    for (const branches of Object.values(byType)) for (const b of branches || []) for (const c of b || []) targets.push(c.node);
    if (!targets.length) continue;
    if (node.alwaysOutputData !== true) bad.push(from + " -> " + targets.join("|"));
    if (node.parameters && node.parameters.alwaysOutputData !== undefined) bad.push(from + ": inside parameters (dropped on import)");
  }
  ok(name + ": table nodes feeding a branch always emit an item", bad.length === 0, bad.join("; "));
}
checkTableFeedsDecision("door", fw);
checkTableFeedsDecision("reconcile", rc);
checkTableFeedsDecision("curator", cu);

// 13. Only an IF owns two branches. A two-output connection on any other node type silently drops the
// second, which sent every plan turn down the "land" path while the comment path never ran.
function checkBranchOwner(name, w) {
  const bad = [];
  for (const [from, byType] of Object.entries(w.connections || {})) {
    const branches = byType.main || [];
    if (branches.length < 2) continue;
    const node = w.nodes.find((n) => n.name === from);
    if (!node || node.type !== "n8n-nodes-base.if") bad.push(from + " is " + (node ? node.type : "missing"));
  }
  ok(name + ": only IF nodes own two branches", bad.length === 0, bad.join("; "));
}
checkBranchOwner("door", fw);
checkBranchOwner("reconcile", rc);
checkBranchOwner("curator", cu);

// 14. Every edge the chains depend on. A missing connection leaves both nodes on the canvas, so the
// structural checks above pass while the chain is dead from that point on. Each check names its edge.
function edge(label, w, from, to) {
  const branches = (w.connections[from] && w.connections[from].main) || [];
  const found = branches.some((b) => (b || []).some((c) => c.node === to));
  ok(label + ": " + from + " -> " + to, found, "missing edge " + from + " -> " + to);
}
const doorEdge = (from, to) => edge("door", fw, from, to);
doorEdge("Forgejo webhook", "Roles");
doorEdge("Evento", "¿Cerrada?");
doorEdge("¿Cerrada?", "¿Cancelar?");
doorEdge("¿Cancelar?", "GET /runs (cancel)");
doorEdge("GET /runs (cancel)", "Seleccionar runs");
doorEdge("Seleccionar runs", "¿Hay runs?");
doorEdge("¿Hay runs?", "POST cancel");
doorEdge("¿Hay runs?", "Resumen cancel");
doorEdge("POST cancel", "Resumen cancel");
doorEdge("Resumen cancel", "Cancelar runs");
doorEdge("¿Cancelar?", "¿Plan?");
doorEdge("Cancelar runs", "Check Cancelar runs");
doorEdge("Check Cancelar runs", "Resultado cancel");
doorEdge("Resultado cancel", "Decisión");
doorEdge("¿Cerrada?", "Etiquetas PR");
doorEdge("Etiquetas PR", "Filtrar pi PR");
doorEdge("Filtrar pi PR", "Guardar PR");
doorEdge("Guardar PR", "¿Issue enlazada?");
doorEdge("Etiquetas issue", "Filtrar pi issue");
doorEdge("Filtrar pi issue", "Guardar issue");
doorEdge("¿Plan?", "Tareas");
doorEdge("¿Plan?", "¿Lanzar?");
doorEdge("Tareas", "¿Duplicado?");
doorEdge("¿Duplicado?", "Reclamar");
doorEdge("Reclamar", "Prep");
doorEdge("¿Duplicado?", "Decisión");
doorEdge("Prep", "¿Prep ok?");
doorEdge("¿Prep ok?", "Sync");
doorEdge("¿Prep ok?", "Detalle plan");
doorEdge("Sync", "¿Sync ok?");
doorEdge("¿Sync ok?", "POST /runs (plan)");
doorEdge("¿Sync ok?", "Detalle plan");
doorEdge("POST /runs (plan)", "Guardar run");
doorEdge("Guardar run", "¿Aceptado plan?");
doorEdge("¿Aceptado plan?", "Espera plan");
doorEdge("¿Aceptado plan?", "¿Lleno plan?");
doorEdge("¿Lleno plan?", "Reintenta plan");
doorEdge("¿Lleno plan?", "Detalle plan");
doorEdge("Reintenta plan", "POST /runs (plan)");
doorEdge("Espera plan", "Ver run");
doorEdge("Ver run", "¿Sigue?");
doorEdge("¿Sigue?", "Espera plan");
doorEdge("¿Sigue?", "¿Bien?");
doorEdge("¿Bien?", "Leer SPEC");
doorEdge("¿Bien?", "Detalle plan");
doorEdge("¿SPEC?", "Abrir issue");
doorEdge("Abrir issue", "¿Issue ok?");
doorEdge("¿Issue ok?", "Comentar spec");
doorEdge("¿Issue ok?", "Detalle plan");
doorEdge("¿SPEC?", "Comentar plan");
doorEdge("Leer SPEC", "Check Leer SPEC");
doorEdge("Check Leer SPEC", "¿SPEC?");
doorEdge("Comentar spec", "¿Comentado spec?");
doorEdge("¿Comentado spec?", "Documentar plan");
doorEdge("Documentar plan", "Check Documentar plan");
doorEdge("Check Documentar plan", "¿Retirar pi:plan?");
doorEdge("¿Retirar pi:plan?", "Quitar pi:plan");
doorEdge("¿Retirar pi:plan?", "Guardar plan");
doorEdge("¿Comentado spec?", "Detalle plan");
doorEdge("Quitar pi:plan", "Check Quitar pi:plan");
doorEdge("Check Quitar pi:plan", "Guardar plan");
doorEdge("Comentar plan", "¿Comentado plan?");
doorEdge("¿Comentado plan?", "Documentar plan");
doorEdge("¿Comentado plan?", "Detalle plan");
doorEdge("Detalle plan", "Guardar fallo");
doorEdge("¿Lanzar?", "Estado build");
doorEdge("¿Lanzar?", "¿Supervisar?");
doorEdge("¿Supervisar?", "Reclamar supervise");
doorEdge("¿Supervisar?", "Decisión");
doorEdge("Reclamar supervise", "Sync supervise");
doorEdge("Sync supervise", "¿Sync sup ok?");
doorEdge("¿Sync sup ok?", "POST /runs (sup)");
doorEdge("¿Sync sup ok?", "Detalle build");
doorEdge("POST /runs (sup)", "Guardar run sup");
doorEdge("Guardar run sup", "¿Aceptado sup?");
doorEdge("¿Aceptado sup?", "Espera sup");
doorEdge("¿Aceptado sup?", "¿Lleno sup?");
doorEdge("¿Lleno sup?", "Reintenta sup");
doorEdge("¿Lleno sup?", "Detalle build");
doorEdge("Reintenta sup", "POST /runs (sup)");
doorEdge("Espera sup", "Ver sup");
doorEdge("Ver sup", "¿Corre sup?");
doorEdge("¿Corre sup?", "Espera sup");
doorEdge("¿Corre sup?", "¿Hecho sup?");
doorEdge("¿Hecho sup?", "Comentar supervise");
doorEdge("¿Hecho sup?", "Detalle build");
doorEdge("Comentar supervise", "¿Comentado sup?");
doorEdge("¿Comentado sup?", "Documentar sup");
doorEdge("Documentar sup", "Check Documentar sup");
doorEdge("Check Documentar sup", "Guardar sup");
doorEdge("¿Comentado sup?", "Detalle build");
doorEdge("Estado build", "Estado plan");
doorEdge("Estado plan", "¿Planificado?");
doorEdge("¿Planificado?", "Dependencias");
doorEdge("Dependencias", "Estado deps");
doorEdge("Estado deps", "¿Libre de bloqueos?");
doorEdge("¿Libre de bloqueos?", "Reclamar build");
doorEdge("¿Libre de bloqueos?", "Aviso bloqueada");
doorEdge("Aviso bloqueada", "Check Aviso bloqueada");
doorEdge("Check Aviso bloqueada", "Decisión");
doorEdge("Reclamar build", "Sync build");
doorEdge("¿Planificado?", "Aviso sin spec");
doorEdge("Aviso sin spec", "Check Aviso sin spec");
doorEdge("Check Aviso sin spec", "Decisión");
doorEdge("Sync build", "¿Sync build ok?");
doorEdge("¿Sync build ok?", "POST /runs (evento)");
doorEdge("¿Sync build ok?", "Detalle build");
doorEdge("POST /runs (evento)", "Guardar run impl");
doorEdge("Guardar run impl", "¿Aceptado impl?");
doorEdge("¿Aceptado impl?", "Espera impl");
doorEdge("¿Aceptado impl?", "¿Lleno impl?");
doorEdge("¿Lleno impl?", "Reintenta impl");
doorEdge("¿Lleno impl?", "Detalle build");
doorEdge("Reintenta impl", "Estado build");
doorEdge("Espera impl", "Ver impl");
doorEdge("Ver impl", "¿Corre impl?");
doorEdge("¿Corre impl?", "Espera impl");
doorEdge("¿Corre impl?", "¿Hecho impl?");
doorEdge("¿Hecho impl?", "Land implement");
doorEdge("Land implement", "¿Land ok?");
doorEdge("¿Land ok?", "Detalle build");
doorEdge("¿Hecho impl?", "Detalle build");
doorEdge("¿Land ok?", "PR del land");
doorEdge("PR del land", "Documentar implement");
doorEdge("Documentar implement", "Check Documentar implement");
doorEdge("Check Documentar implement", "Sync PR");
doorEdge("Sync PR", "¿Sync PR ok?");
doorEdge("¿Sync PR ok?", "Cuerpo review");
doorEdge("¿Sync PR ok?", "Detalle build");
doorEdge("Cuerpo review", "Run review");
doorEdge("Run review", "Guardar run rev");
doorEdge("Guardar run rev", "¿Aceptado rev?");
doorEdge("¿Aceptado rev?", "Espera rev");
doorEdge("¿Aceptado rev?", "¿Lleno rev?");
doorEdge("¿Lleno rev?", "Reintenta rev");
doorEdge("¿Lleno rev?", "Detalle build");
doorEdge("Reintenta rev", "Cuerpo review");
doorEdge("Espera rev", "Ver rev");
doorEdge("Ver rev", "¿Corre rev?");
doorEdge("¿Hecho rev?", "Comentar review");
doorEdge("¿Hecho rev?", "Detalle build");
doorEdge("Comentar review", "¿Comentado review?");
doorEdge("¿Comentado review?", "Documentar review");
doorEdge("Documentar review", "Check Documentar review");
doorEdge("Check Documentar review", "Sync PR 2");
doorEdge("¿Comentado review?", "Detalle build");
doorEdge("Sync PR 2", "¿Sync PR 2 ok?");
doorEdge("¿Sync PR 2 ok?", "Estado PR");
doorEdge("Estado PR", "¿PR abierta?");
doorEdge("¿PR abierta?", "Cuerpo integrate");
doorEdge("¿PR abierta?", "Aviso PR");
doorEdge("Aviso PR", "Check Aviso PR");
doorEdge("Check Aviso PR", "Decisión");
doorEdge("¿Sync PR 2 ok?", "Detalle build");
doorEdge("Cuerpo integrate", "Run integrate");
doorEdge("Run integrate", "Guardar run int");
doorEdge("Guardar run int", "¿Aceptado int?");
doorEdge("¿Aceptado int?", "Espera int");
doorEdge("¿Aceptado int?", "¿Lleno int?");
doorEdge("¿Lleno int?", "Reintenta int");
doorEdge("¿Lleno int?", "Detalle build");
doorEdge("Reintenta int", "Cuerpo integrate");
doorEdge("Espera int", "Ver int");
doorEdge("Ver int", "¿Corre int?");
doorEdge("¿Hecho int?", "Leer work");
doorEdge("¿Hecho int?", "Detalle build");
doorEdge("Leer work", "Check Leer work");
doorEdge("Check Leer work", "¿Tocó algo?");
doorEdge("¿Tocó algo?", "Land integrate");
doorEdge("Land integrate", "¿Land int ok?");
doorEdge("¿Land int ok?", "Detalle build");
doorEdge("¿Tocó algo?", "Comentar integrate");
doorEdge("¿Land int ok?", "Comentar integrate");
doorEdge("Comentar integrate", "¿Comentado integrate?");
doorEdge("¿Comentado integrate?", "Documentar integrate");
doorEdge("Documentar integrate", "Check Documentar integrate");
doorEdge("Check Documentar integrate", "Guardar build");
doorEdge("¿Comentado integrate?", "Detalle build");
doorEdge("Detalle build", "Guardar build fallo");
doorEdge("Guardar build fallo", "Fallo build");
doorEdge("Detalle plan", "Guardar fallo");
doorEdge("Guardar fallo", "Fallo plan");
doorEdge("Guardar issue", "Cerrar issue");
doorEdge("Cerrar issue", "Refrescar wiki");
doorEdge("¿Issue enlazada?", "Refrescar wiki");
doorEdge("Refrescar wiki", "Check Refrescar wiki");
doorEdge("Check Refrescar wiki", "Decisión");
const recEdge = (from, to) => edge("reconcile", rc, from, to);
recEdge("Cada 10 min", "¿Corre algo?");
recEdge("¿Corre algo?", "Ocupado");
recEdge("Ocupado", "¿Libre?");
recEdge("¿Libre?", "Tareas · approved");
recEdge("Tareas · approved", "Issues pi:approved");
recEdge("Issues pi:approved", "Aprobado perdido");
recEdge("Aprobado perdido", "¿Hay aprobado?");
recEdge("¿Hay aprobado?", "Repetir aprobado");
recEdge("¿Hay aprobado?", "PRs cerradas");
recEdge("Repetir aprobado", "¿Replay aprobado?");
recEdge("¿Replay aprobado?", "PRs cerradas");
recEdge("PRs cerradas", "Merge perdido");
recEdge("Merge perdido", "¿Hay merge?");
recEdge("¿Hay merge?", "Repetir merge");
recEdge("¿Hay merge?", "Issues pi:plan");
recEdge("Repetir merge", "¿Replay merge?");
recEdge("¿Replay merge?", "Issues pi:plan");
recEdge("Issues pi:plan", "Reciente");
recEdge("Reciente", "Comentarios");
recEdge("Comentarios", "Candidato");
recEdge("Candidato", "Tareas · cron");
recEdge("Tareas · cron", "¿Nuevo?");
recEdge("¿Nuevo?", "Evento sintético");
recEdge("Evento sintético", "Repetir evento");

// 17. A reference that names nothing answers undefined without a word. Every $('Name') / $("Name")
// anywhere in the file — jsCode, SSH command, HTTP body, table columns — must name a node it carries.
// $json, $input and a bare $( are not node references; a shell $(cmd) has no quoted name after it.
function nodeRefs(name, file, w) {
  const raw = fs.readFileSync(file, "utf8");
  const names = new Set(w.nodes.map((n) => n.name));
  const missing = new Set();
  const re = /\$\(\s*(?:'([^']*)'|\\"([^"\\]*)\\")/g;
  let m;
  while ((m = re.exec(raw))) {
    const ref = m[1] !== undefined ? m[1] : m[2];
    if (!names.has(ref)) missing.add(ref + " (in " + name + ")");
  }
  ok(name + ": every $('node') names a node", missing.size === 0, [...missing].join(", "));
}
nodeRefs("door", path.join(DIR, "core-run.json"), fw);
nodeRefs("reconcile", path.join(DIR, "core-reconcile.json"), rc);
nodeRefs("curator", path.join(DIR, "core-curator.json"), cu);

// 18. nixos-pi-agent cannot traverse /var/lib/pi-agent (0750 pi-runner), so a read there as the
// login user answers "no" while the file is there. That is what made Leer SPEC, Leer work and every
// Comentar reply "opinion" / "no" / "no-handoff", and the branches took the wrong door.
function taskTreeReads(name, w) {
  const bad = [];
  const reads = /\[\s+-[a-zA-Z]+|\btest\s+-[a-zA-Z]+|\bfind\s|\bls\s|\bcat\s/;
  for (const n of w.nodes) {
    if (n.type !== "n8n-nodes-base.ssh") continue;
    // Line by line: a command that mixes a correct read with a wrong one passed the check when the
    // whole string carried a single `-u pi-land`.
    for (const line of String(n.parameters.command || "").split("\n")) {
      if (!line.includes("/var/lib/pi-agent") || !reads.test(line)) continue;
      if (/-u\s+pi-land\b/.test(line) || /sudo\s+-n\s+cat\b/.test(line)) continue;
      bad.push(n.name + ": " + line.trim().slice(0, 60));
    }
  }
  ok(name + ": task-tree reads run as pi-land or root", bad.length === 0, bad.slice(0, 4).join("; "));
}
taskTreeReads("door", fw);
taskTreeReads("reconcile", rc);
taskTreeReads("curator", cu);

// 19. Evento keeps a hand copy of pi-run's catalogue because n8n cannot read models.json. A base id
// missing on either side decides needs-human before any run, or serves an id pi-run rejects.
const catalog = JSON.parse(fs.readFileSync(path.join(__dirname, "../../hosts/nixos-pi-agent/config/models.json"), "utf8"));
const served = catalog.providers["llama-swap"].models.map((m) => m.id).filter((id) => !id.includes(":"));
const mirrorBlock = /const MODELS = \[([\s\S]*?)\];/.exec(node("Evento", fw))[1];
const mirror = [...mirrorBlock.matchAll(/'([^']+)'/g)].map((m) => m[1]).filter((id) => !id.includes(":"));
ok("door: Evento mirrors every catalogue base id", served.every((id) => mirror.includes(id)), "missing from the mirror: " + served.filter((id) => !mirror.includes(id)).join(", "));
ok("door: Evento names no model the catalogue lacks", mirror.every((id) => served.includes(id)), "not in the catalogue: " + mirror.filter((id) => !served.includes(id)).join(", "));

// 20. One row per role: Evento and the bodies look a role up by name, and a missing row falls back
// to the default model in silence.
const roleRows = fs.readFileSync(path.join(__dirname, "factory_roles.csv"), "utf8")
  .split(/\r?\n/).slice(1).map((line) => line.split(",")[0].trim()).filter(Boolean);
const wantedRoles = ["planner", "implementer", "reviewer", "integrator", "supervisor", "curator"];
ok("the roles table carries every role", wantedRoles.every((r) => roleRows.includes(r)), "missing: " + wantedRoles.filter((r) => !roleRows.includes(r)).join(", "));

// 21. Every node must be reachable from a trigger. An orphaned node looks correct on the canvas and
// in the edge checks, and never runs: Leer SPEC was orphaned while ¿Bien? pointed straight at ¿SPEC?,
// so the close never commented the spec and every plan turn took the opinion branch. Sticky notes are
// documentation, not work.
function reachable(name, w) {
  const succ = new Map(w.nodes.map((n) => [n.name, []]));
  for (const [from, byType] of Object.entries(w.connections || {})) {
    for (const branches of Object.values(byType)) {
      for (const b of branches || []) for (const c of b || []) (succ.get(from) || []).push(c.node);
    }
  }
  const seen = new Set();
  const walk = (n) => {
    if (seen.has(n)) return;
    seen.add(n);
    for (const s of succ.get(n) || []) walk(s);
  };
  w.nodes.filter((n) => /webhook|schedule|manualTrigger/i.test(n.type)).forEach((n) => walk(n.name));
  const orphans = w.nodes
    .filter((n) => !/stickyNote/.test(n.type))
    .filter((n) => !seen.has(n.name))
    .map((n) => n.name);
  ok(name + ": every node is reachable from a trigger", orphans.length === 0, "unreachable: " + orphans.join(", "));
}
reachable("door", fw);
reachable("reconcile", rc);
reachable("curator", cu);

// 22. An n8n parameter that carries an expression must start with '='; without it the node calls a
// URL or a shell command whose {{ … }} is literal. The label cleanup shipped like that and 404'd in
// silence behind neverError.
function expressionsMarked(name, w) {
  const bad = [];
  const walk = (nodeName, path, v) => {
    if (typeof v === "string") {
      if (v.includes("{{") && !v.startsWith("=")) bad.push(nodeName + "." + path);
      return;
    }
    if (Array.isArray(v)) return v.forEach((x, i) => walk(nodeName, path + "[" + i + "]", x));
    if (v && typeof v === "object") for (const [k, x] of Object.entries(v)) walk(nodeName, path + "." + k, x);
  };
  for (const n of w.nodes) walk(n.name, "parameters", n.parameters);
  ok(name + ": every expression starts with '='", bad.length === 0, bad.slice(0, 8).join(", "));
}
expressionsMarked("door", fw);
// 25. A gate that reads an exit code must be fed by the node that produced it. ¿Land ok? sat behind
// ¿Hecho impl?, whose item is the poll's — no code — so the land was reported failed without running.
function codeGateFeeder(name, w) {
  const bad = [];
  const byType = new Map(w.nodes.map((n) => [n.name, n.type]));
  for (const n of w.nodes) {
    if (n.type !== "n8n-nodes-base.if") continue;
    const conds = (n.parameters.conditions && n.parameters.conditions.conditions) || [];
    const readsCode = conds.some((c) => String(c.leftValue || "").includes("$json.code"));
    if (!readsCode) continue;
    const feeders = Object.entries(w.connections || {})
      .filter(([, branches]) => Object.values(branches).some((bs) => bs.some((b) => (b || []).some((c) => c.node === n.name))))
      .map(([from]) => from);
    const producers = feeders.filter((f) => byType.get(f) === "n8n-nodes-base.ssh");
    if (!producers.length) bad.push(n.name + " <- " + feeders.join(","));
  }
  ok(name + ": every exit-code gate reads an SSH node", bad.length === 0, bad.join("; "));
}
codeGateFeeder("door", fw);
codeGateFeeder("curator", cu);

expressionsMarked("reconcile", rc);
expressionsMarked("curator", cu);

// 23. A poll loop reads a state an API blip does not carry. The IF that loops back to a Wait must
// count a missing state as "still running" and carry a retry budget, or one 500 ends the phase as a
// failure while the run keeps working.
function pollTreatsBlip(name, w) {
  const bad = [];
  const waits = new Set(w.nodes.filter((n) => n.type === "n8n-nodes-base.wait").map((n) => n.name));
  for (const n of w.nodes) {
    if (n.type !== "n8n-nodes-base.if") continue;
    const branches = (w.connections[n.name] && w.connections[n.name].main) || [];
    const loops = (branches[0] || []).some((c) => waits.has(c.node));
    if (!loops) continue;
    const left = String((((n.parameters.conditions || {}).conditions || [])[0] || {}).leftValue || "");
    const retry = ((branches[0] || []) || []).map((c) => c.node).some((t) => /^Reintenta/.test(t));
    const statePoll = left.includes("$json.state");
    if (!statePoll && !retry) continue;
    if (!left.includes("$runIndex")) bad.push(n.name + ": no retry budget");
    if (statePoll && !left.includes("'running'")) bad.push(n.name + ": no running fallback");
  }
  ok(name + ": every poll survives an error body and is bounded", bad.length === 0, bad.join(", "));
}
pollTreatsBlip("door", fw);

// A 409 is not always the lock. A finished battery leaves its folder holding batches.tsv and
// coreapi refuses a second launch into it forever; retrying that through the whole budget hides the
// one decision a human has — archive the old result or pick another client id. The busy loop must
// exclude that cause by name.
{
  const busy = fw.nodes.find((n) => n.name === "Busy 409?") || { parameters: {} };
  const left = String(((((busy.parameters || {}).conditions || {}).conditions || [])[0] || {}).leftValue || "");
  ok(
    "door: the busy retry stops on a finished battery folder",
    left.includes("409") && left.includes("batches.tsv") && left.includes("$runIndex"),
    left,
  );
}
pollTreatsBlip("curator", cu);

// 24. The reconcile reads the newest page of comments, not the first: on a thread longer than one
// page the oldest comment would be replayed forever and the new one never seen.
{
  const urlOf = (comments, repository = { full_name: "o/r" }) => {
    const raw = String(rc.nodes.find((n) => n.name === "Comentarios").parameters.url);
    const expr = raw.replace(/^=\{\{/, "").replace(/\}\}$/, "");
    return run(
      "const url = (" + expr + ");\nreturn [{ json: { url } }];",
      { input: [{ json: { number: 4, comments, repository } }] },
    )[0].json.url;
  };
  ok("comments prefer the issue repo and fall back to the sandbox",
    urlOf(3).includes("/repos/o/r/issues/4/") && urlOf(3, null).includes(`/repos/${sandbox}/issues/4/`));
  ok("a short thread reads page 1", urlOf(3).endsWith("/comments?limit=50&page=1"), urlOf(3));
  ok("a long thread reads its last page", urlOf(120).endsWith("/comments?limit=50&page=3"), urlOf(120));
  ok("an unknown count still reads page 1", urlOf(0).endsWith("/comments?limit=50&page=1"), urlOf(0));
  const replayOk = (statusCode) => {
    try {
      run(node("¿Replay ok?", rc), { input: [{ json: { statusCode } }] });
      return "ok";
    } catch (e) {
      return "threw";
    }
  };
  ok("a replayed event that lands passes", replayOk(200) === "ok");
  ok("a refused replay fails the execution", replayOk(404) === "threw");
}

// 26. A node's canvas position is [x, y]. A Set node shipped with its position stringified from its
// id; n8n places such a node nowhere, and the import is the only place it would be noticed.
for (const [name, wf] of [["door", fw], ["reconcile", rc], ["curator", cu]]) {
  const bad = wf.nodes
    .filter((n) => !Array.isArray(n.position) || n.position.length !== 2 || n.position.some((v) => typeof v !== "number"))
    .map((n) => n.name);
  ok(name + ": every node has a canvas position", bad.length === 0, bad.join(", "));
}

// 27. A token handed to curl with -H "Authorization: token $T" is in argv, which every user of the
// host can read; the header goes on stdin with -H @-.
function tokenOnStdin(name, w) {
  const bad = w.nodes
    .filter((n) => n.type === "n8n-nodes-base.ssh" && /-H\s+"Authorization/.test(String(n.parameters.command || "")))
    .map((n) => n.name);
  ok(name + ": no token in curl argv", bad.length === 0, bad.join(", "));
}
tokenOnStdin("door", fw);
tokenOnStdin("reconcile", rc);
tokenOnStdin("curator", cu);

// 28. Notification text travels literally over stdin, even through shell interpolation.
const literal = "don't expand $(echo unsafe) `echo unsafe` $HOME";
for (const name of ["Fallo plan", "Fallo build"]) {
  const nodes = { [name.replace("Fallo", "Detalle")]: { detail: literal },
    "Guardar run": { run_id: "20261215T201901Z-c69610" } };
  const normal = simulate(name, { nodes, answer: "" });
  const blocked = simulate(name, { nodes, answer: literal });
  ok(name + " reports the run, execution and literal detail", normal.status === 0 &&
    normal.stdout.includes("20261215T201901Z-c69610") && normal.stdout.includes("executions/1093") &&
    normal.stdout.includes("Detail: " + literal) && normal.stderr.includes("-action needs-human"));
  ok(name + " consumes the approval so removing pi:needs-human cannot re-fire the phase",
    normal.stderr.includes("-action remove-approval"), normal.stderr);
  ok(name + " quotes the blocked question and the right retry", blocked.stdout.includes(literal) &&
    blocked.stdout.includes(name === "Fallo plan" ? "comment again with pi:plan" : "apply pi:approved again"));
  for (const failVerb of ["inspect", "notify", "labels"]) {
    const failed = simulate(name, { nodes, failVerb });
    ok(name + " propagates " + failVerb + " failure", failed.status !== 0);
    if (failVerb === "inspect") {
      ok(name + " still notifies and closes the task when the blocked read fails",
        failed.stderr.includes("notify -repo-slug pablo/x -n 7") &&
        failed.stderr.includes("-action needs-human"), failed.stderr);
    }
    if (failVerb === "notify") {
      ok(name + " still closes the task when the notification fails",
        failed.stderr.includes("-action needs-human"), failed.stderr);
    }
  }
}
for (const name of ["Aviso PR", "Aviso bloqueada", "Aviso sin spec"]) {
  const args = { nodes: { "Estado plan": { reason: literal } }, json: { state: literal, blocked: literal } };
  const note = simulate(name, args);
  ok(name + " notifies once with literal text", note.status === 0 && note.stdout.includes(literal) &&
    note.stderr.trim() === "notify -repo-slug pablo/x -n 7" && simulate(name, { ...args, failVerb: "notify" }).status !== 0);
}

// Execution 1093: a supervisor failure must finish the same task as the claim.
{
  const mention = commentOn([], { number: 44, body: "@pi-bot explain the plan" });
  mention.comment.id = 2903;
  const issue = evento("issue_comment", mention);
  const pr = evento("issue_comment", { ...mention, issue: { ...mention.issue, number: 52, pull_request: {}, body: "Closes #44" } });
  const params = (name) => fw.nodes.find((n) => n.name === name).parameters;
  const evaluate = (expr, nodes) => new Function("$", "$execution", `return (${expr})`)(
    (name) => ({ isExecuted: name in nodes, first: () => ({ json: nodes[name] }) }), { id: "1093" });
  const row = (name, event) => Object.fromEntries(Object.entries(params(name).columns.value).map(
    ([key, value]) => [key, value.startsWith("={{") ? evaluate(value.slice(3, -2), { Evento: event }) : value]));
  for (const event of [issue, pr]) {
    for (const [name, state] of [["Guardar build fallo", "failed"], ["Guardar sup", "done"]]) {
      const r = row(name, event);
      ok(`supervisor on #${event.number} records ${state} on task 44`,
        r.phase === "supervise" && r.state === state && r.issue === 44 && r.task === "44" && r.last_comment_id === 2903, JSON.stringify(r));
    }
  }
  const build = row("Guardar build fallo", approvedIssue);
  ok("a failed build stays a build", build.issue === 7 && build.phase === "build" && build.state === "failed" && build.last_comment_id === null);

  // Run the exported command offline, including the choice of thread.
  const rid = "20261215T201901Z-c69610";
  function report(event, failure, runs) {
    const detail = run(node("Detalle build", fw), { input: [{ json: failure }], nodes: { Evento: event } })[0].json;
    const nodes = { Evento: event, "Detalle build": detail, ...runs };
    const { stdout, stderr, status } = simulate("Fallo build", { nodes, answer: "stale-question" });
    return { text: stdout, calls: stderr.trim().split("\n"), status };
  }
  for (const [event, failure, runs, expected] of [
    [issue, { state: "failed", exit: 1, error: "private-error" }, { "Guardar run sup": { run_id: rid } }, /exit 1/i],
    [pr, { stderr: "private-error", code: 1 }, {}, /sync/i],
  ]) {
    const reply = report(event, failure, runs);
    ok(`supervisor failure replies once on #${event.number} without relabeling`,
      reply.status === 0 && reply.calls.join() === `notify -repo-slug pablo/x -n ${event.number}`, JSON.stringify(reply));
    ok(`supervisor failure on #${event.number} reports safe diagnostics`,
      /supervisor/i.test(reply.text) && /failed/i.test(reply.text) && expected.test(reply.text) &&
      reply.text.includes("executions/1093") && (!failure.exit || reply.text.includes(rid)) &&
      !/private-|stale-question|pi:approved/.test(reply.text), reply.text);
  }
  const blocked = report(approvedIssue, { code: 1 }, {});
  ok("blocked builds still ask for reapproval and look up labels",
    blocked.text.includes("stale-question") && blocked.text.includes("pi:approved") && blocked.calls.some(call => call.endsWith("-action needs-human")));
  const notifyFail = simulate("Fallo build", {
    nodes: { Evento: issue, "Detalle build": { detail: "run exit 1" }, "Guardar run sup": { run_id: rid } },
    failVerb: "notify",
  });
  ok("supervisor failure reports a failed notification without relabeling",
    notifyFail.status !== 0 && !notifyFail.stderr.includes("-action needs-human"), notifyFail.stderr);
}

// 29. The door's issue call must match the verb's contract: no -n (it opens issues, not comments),
// the manifest and the single-issue fallback, and the spec to append the links to.
{
  const cmd = String((fw.nodes.find((n) => n.name === "Abrir issue") || { parameters: {} }).parameters.command || "");
  ok(
    "door: Abrir issue calls the issue verb with no number",
    cmd.includes("pi-land issue") &&
      !/pi-land issue[^\n]*-n\s/.test(cmd) &&
      cmd.includes("-file work/new-issues.md") &&
      cmd.includes("-file work/new-issue.md") &&
      cmd.includes("-append work/SPEC.md"),
    cmd.slice(0, 160),
  );
}

// 30. The dependency gate: the tracker's link is what makes a split issue wait. A failed read must
// close the door, not open it.
{
  const deps = (items) => run(node("Estado deps", fw), { input: items.map((v) => ({ json: v })) })[0].json;
  ok("no dependencies is free", deps([]).free === true);
  ok("the empty item is not a dependency", deps([{}]).free === true);
  ok("a closed dependency is free", deps([{ number: 7, state: "closed" }]).free === true);
  const blocked = deps([{ number: 7, state: "open" }, { number: 8, state: "open" }]);
  ok("open dependencies block and are named", blocked.free === false && blocked.blocked === "#7, #8", JSON.stringify(blocked));
  ok("a failed check blocks", deps([{ message: "boom" }]).free === false);
}

// 31. pi-land resolves the plan label by name, never by a stale delivery id.
{
  const result = simulate("Quitar pi:plan");
  ok("door: remove the plan label by name", result.status === 0 &&
    result.stderr.trim() === "labels -repo-slug pablo/x -n 7 -action remove-plan" &&
    simulate("Quitar pi:plan", { failVerb: "labels" }).status !== 0);
}

// 32. An SSH node without its credential imports with an empty dropdown and fails before the
// command runs. Every node that talks to the host must carry the one the working nodes use.
for (const [name, wf] of [["door", fw], ["reconcile", rc], ["curator", cu]]) {
  const bad = wf.nodes
    .filter((n) => n.type === "n8n-nodes-base.ssh")
    .filter((n) => !n.credentials || !n.credentials.sshPrivateKey || n.credentials.sshPrivateKey.id !== "piagent024cred01")
    .map((n) => n.name);
  ok(name + ": every SSH node carries the host credential", bad.length === 0, bad.join(", "));
}

// 33. Exercise both branches without a server or a real SSH connection.
{
  const find = name => fw.nodes.find(n => n.name === name);
  const list = find("GET /runs (cancel)"), post = find("POST cancel");
  ok("door: no token reads or privileged shell utilities", [fw, cu].every(workflow =>
    workflow.nodes.every(n => !/\/token|sudo -n (?:-u pi-land )?(?:cat|test|sh)\b/.test(n.parameters.command || ""))));
  ok("door: cancellation uses authenticated CoreAPI requests", list && post &&
    list.parameters.method === "GET" && list.parameters.url === "http://192.168.18.24:8097/runs" &&
    post.parameters.method === "POST" && post.parameters.url === "=" + list.parameters.url + "/{{ $json.id }}/cancel" &&
    post.parameters.options.timeout > 30000 && [list, post].every(n =>
      n.credentials.httpHeaderAuth.name === "N8N to CoreAPI" && n.parameters.options.response.response.fullResponse &&
      n.onError === "continueRegularOutput" && n.alwaysOutputData));
  if (list && post) {
    const first = { stage: "task", state: "running", id: "20261215T201901Z-c69610" };
    const second = { ...first, state: "queued", id: "20261215T201902Z-c69611" };
    const response = body => ({ statusCode: 200, body });
    const cancel = (payload, replies, expected) => {
      const selected = run(node("Seleccionar runs", fw), { input: [{ json: payload }] });
      const expr = find("¿Hay runs?").parameters.conditions.conditions[0].leftValue;
      const targets = selected.filter(item => new Function("$json", "return (" + expr.slice(3, -2) + ")")(item.json));
      ok("cancel selects exactly the eligible ids", targets.map(item => item.json.id).join() === expected.join());
      const input = targets.length ? replies.map(json => ({ json })) : selected;
      const summary = run(node("Resumen cancel", fw), { input, nodes: { "Seleccionar runs": selected } });
      const note = simulate("Cancelar runs", { json: summary[0].json });
      ok("one cancellation comment, no label changes", summary.length === 1 && note.status === 0 &&
        note.stderr.trim() === "notify -repo-slug pablo/x -n 7");
      let failed = false;
      try { run(node("Resultado cancel", fw), { input: [{ json: { code: 0 } }], nodes: { "Resumen cancel": summary } }); }
      catch { failed = true; }
      return { text: note.stdout, failed };
    };
    const ignored = [{ ...first, stage: "core" }, { ...second, state: "done" }];
    const empty = cancel(response({ runs: ignored }), [], []);
    ok("no eligible task reports nothing running", !empty.failed && empty.text.includes("nothing was running"));
    const reply = login => evento("issue_comment", commentOn(["pi:cancel"], { login, body: empty.text }));
    ok("the cancellation reply cannot trigger another cancellation", reply("pi-bot").decision === "ignore");
    ok("a human comment still honors pi:cancel", reply("someone").decision === "cancel");
    const done = response({ ...first, state: "cancelled" });
    const secondDone = response({ ...second, state: "cancelled" });
    const both = cancel(response({ runs: [first, ...ignored, second] }),
      [done, secondDone], [first.id, second.id]);
    ok("only confirmed cancellations count", !both.failed && both.text.includes(first.id) &&
      both.text.includes(second.id) && both.text.includes("Remove pi:cancel"));
    const reversed = cancel(response({ runs: [first, second] }), [secondDone, done], [first.id, second.id]);
    ok("cancellation replies are matched by run id, not reply order",
      !reversed.failed && reversed.text.includes("stopped " + first.id) &&
      reversed.text.includes("stopped " + second.id), JSON.stringify(reversed));
    for (const bad of [{ error: "transport" }, { statusCode: 500 }, response({}), response({ runs: [{ ...first, id: "../bad" }] })]) {
      const out = cancel(bad, [], []);
      ok("a failed list cannot look empty", out.failed && /fail/i.test(out.text) && !out.text.includes("nothing was running"));
    }
    for (const bad of [{ error: "transport" }, { ...done, statusCode: 500 }, done, response(second), response({ ...second, state: "done" })]) {
      const out = cancel(response({ runs: [first, second] }), [done, bad], [first.id, second.id]);
      ok("partial cancellation reports the failed id and fails after notification",
        out.failed && out.text.includes(first.id) && out.text.includes(second.id) && /fail/i.test(out.text) &&
        !out.text.includes("stopped " + second.id));
    }
  }
}

// 34. Missing or unpublishable phase documentation fails the execution. Each phase reads
// its own run's immutable snapshot, not the shared scratch another run may overwrite.
for (const [name, phase, runNode] of [
  ["Documentar plan", "plan", "Guardar run"],
  ["Documentar implement", "implement", "Guardar run impl"],
  ["Documentar review", "review", "Guardar run rev"],
  ["Documentar integrate", "integrate", "Guardar run int"],
  ["Documentar sup", "supervise", "Guardar run sup"],
]) {
  const run = { run_id: phase + "-id" };
  const result = simulate(name, { nodes: { [runNode]: run } });
  const expected = `-file artifacts/${run.run_id}/wiki.md`;
  ok(name + " requires its phase wiki snapshot", result.status === 0 &&
    result.stderr.includes("-phase " + phase) && result.stderr.includes(expected) &&
    simulate(name, { nodes: { [runNode]: run }, failVerb: "wiki" }).status !== 0, result.stderr);
}

// Walk the exported phase tail with fresh SSH items. A fan-out would publish or finish twice.
{
  const tails = [
    ["¿Bien?", "spec", "plan", "Guardar run", "planned"],
    ["¿Bien?", "opinion", "plan", "Guardar run", "opinion"],
    ["¿Hecho impl?", "", "implement", "Guardar run impl", "Sync PR"],
    ["¿Hecho rev?", "", "review", "Guardar run rev", "Sync PR 2"],
    ["¿Hecho int?", "yes", "integrate", "Guardar run int", "built"],
    ["¿Hecho int?", "no", "integrate", "Guardar run int", "built"],
    ["¿Hecho sup?", "", "supervise", "Guardar run sup", "done"],
  ];
  function walk(start, answer, phase, runName, fault, failure) {
    const sup = phase === "supervise";
    const event = { ...approvedIssue, decision: sup ? "supervise" : phase === "plan" ? "plan" : "build",
      task: "7", number: sup ? 52 : 7, linked_issue: sup ? 7 : null, comment_id: 33 };
    const nodes = { Evento: event, [runName]: { run_id: phase + "-id" } };
    if (["review", "integrate"].includes(phase)) nodes["Guardar run impl"] = { run_id: "implement-id" };
    if (phase === "integrate") nodes["Guardar run rev"] = { run_id: "review-id" };
    if (["review", "integrate"].includes(phase)) nodes["PR del land"] = { pr: 52 };
    const trace = [];
    let json = { state: fault === start ? "failed" : "done", exit: 1 };
    const value = expr => typeof expr === "string" && expr.startsWith("={{")
      ? new Function("$json", "$", `return (${expr.slice(3, -2)})`)(json,
        key => ({ isExecuted: key in nodes, first: () => ({ json: nodes[key] }) })) : expr;
    for (let name = start; name; ) {
      if (trace.length > 20) throw Error("cycle");
      const n = fw.nodes.find(x => x.name === name);
      const p = n.parameters;
      let output = 0;
      if (["Sync PR", "Sync PR 2"].includes(name)) return [...trace, name];
      if (n.type.endsWith(".if")) {
        const c = p.conditions.conditions[0];
        output = value(c.leftValue) === (c.operator.operation === "true" ? true : c.rightValue) ? 0 : 1;
      } else if (p.command) {
        trace.push(name);
        if (name.startsWith("Fallo ")) {
          const note = simulate(name, { nodes, answer: "" });
          if (note.status || !note.stdout.includes(phase + "-id") ||
              !note.stderr.includes(`notify -repo-slug pablo/x -n ${event.number}\n`) ||
              (sup && note.stderr.includes("labels"))) throw Error("wrong failure notification");
        }
        if (fault === name && failure.error && n.onError !== "continueRegularOutput") throw Error("transport stopped");
        const stdout = name === "Land implement" ? "/pulls/52" : name.startsWith("Leer ") ? answer : "";
        json = fault === name ? failure : { code: 0, stdout };
      } else if (p.jsCode) {
        json = run(p.jsCode, { nodes, input: [{ json }] })[0].json;
        if (name.startsWith("Detalle ")) trace.push(name);
      } else {
        json = Object.fromEntries(Object.entries(p.columns.value).map(([k, v]) => [k, value(v)]));
        trace.push(`${json.phase}/${json.state}/${json.issue}/${json.task}`);
      }
      nodes[name] = json;
      const next = fw.connections[name]?.main[output] || [];
      if (next.length > 1) throw Error("fan-out at " + name);
      name = next[0]?.node;
    }
    return trace;
  }
  for (const [start, answer, phase, runName, end] of tails) {
    const wiki = "Documentar " + (phase === "supervise" ? "sup" : phase);
    const group = phase === "plan" ? "plan" : "build";
    const claim = phase === "supervise" ? phase : group;
    const success = end.startsWith("Sync") ? end : `${claim}/${end}/7/7`;
    const failed = [`Detalle ${group}`, `${claim}/failed/7/7`, `Fallo ${group}`];
    const prefix = phase === "plan" ? ["Leer SPEC", ...(answer === "spec" ? ["Abrir issue", "Comentar spec"] : ["Comentar plan"])]
      : phase === "implement" ? ["Land implement"]
      : phase === "integrate" ? ["Leer work", ...(answer === "yes" ? ["Land integrate"] : []), "Comentar integrate"]
      : [`Comentar ${phase}`];
    const path = [...prefix, wiki, ...(answer === "spec" ? ["Quitar pi:plan"] : [])];
    function check(fault, failure, expected) {
      const label = `${phase} ${answer} ${fault || "success"} ${JSON.stringify(failure)}`;
      try {
        const trace = walk(start, answer, phase, runName, fault, failure);
        ok(label, trace.join() === expected.join(), trace.join());
      } catch (e) { ok(label, false, e.message); }
    }
    check(null, {}, [...path, success]);
    check(start, {}, failed);
    for (const failure of [{ code: 1 }, { error: "transport" }]) {
      check(wiki, failure, [...prefix, wiki, ...failed]);
      for (const step of ["Leer SPEC", "Quitar pi:plan", "Leer work"]) {
        if (path.includes(step)) check(step, failure, [...path.slice(0, path.indexOf(step) + 1), ...failed]);
      }
    }
  }
  const notice = fw.nodes.find(n => n.name === "Aviso PR");
  ok("a failed closed-PR notice closes the build claim", notice.onError === "continueRegularOutput" &&
    fw.connections["Check Aviso PR"].main[1]?.[0]?.node === "Detalle build");
}

// 35. The failed row lands even when the note cannot: the insert runs before the comment, so a
// Forgejo outage leaves `failed` recorded instead of a `running` claim that blocks the issue.
// The note's only predecessor is the insert, and the message it quotes is captured before it.
for (const [note, insert, detalle] of [
  ["Fallo plan", "Guardar fallo", "Detalle plan"],
  ["Fallo build", "Guardar build fallo", "Detalle build"],
]) {
  const incoming = (to) => Object.entries(fw.connections || {})
    .filter(([, byType]) => Object.values(byType).some((bs) => bs.some((b) => (b || []).some((c) => c.node === to))))
    .map(([from]) => from);
  const toNote = incoming(note);
  const toInsert = incoming(insert);
  ok(
    "door: " + insert + " lands before " + note,
    toNote.length === 1 && toNote[0] === insert && toInsert.length > 0 && toInsert.every((f) => f === detalle),
    note + " <- " + toNote.join(",") + " | " + insert + " <- " + toInsert.join(","),
  );
  const capture = fw.nodes.find((n) => n.name === detalle) || {};
  ok(
    "door: " + detalle + " keeps the failed step's message",
    capture.type === "n8n-nodes-base.code" && String((capture.parameters || {}).jsCode || "").includes("$json.stderr"),
    capture.name,
  );
  // The insert can fail on its own (a missing table, a renamed column). The note is the human's
  // only signal, so it runs even then; silence would leave a failed phase invisible.
  const insertNode = fw.nodes.find((n) => n.name === insert) || {};
  ok(
    "door: " + insert + " lets the note run when the row cannot land",
    insertNode.onError === "continueRegularOutput",
    String(insertNode.onError),
  );
  // A blocked plan has no specification to re-approve: approving would start a build against a
  // spec nobody wrote, so its note must send the human back into the dialogue. Checked once, on
  // the plan's own note.
  if (insert === "Guardar fallo") {
    const planNote = String((fw.nodes.find((x) => x.name === "Fallo plan") || { parameters: {} }).parameters.command || "");
    ok(
      "door: a blocked plan asks for a comment, not an approval",
      planNote.includes("comment again with pi:plan") && !planNote.includes("apply pi:approved"),
      planNote.slice(-160),
    );
  }
}

// A label event carries no comment id, and a failure row (or a build claim) stores null. Comparing
// String(null) with String(null) read every label-driven build as a redelivery and dropped the
// approval in silence; the dedupe only speaks about a comment that exists.
{
  const dup = fw.nodes.find((n) => n.name === "¿Duplicado?") || { parameters: {} };
  const left = String(((((dup.parameters || {}).conditions || {}).conditions || [])[0] || {}).leftValue || "");
  ok(
    "door: the dedupe ignores an event that carries no comment",
    left.includes("comment_id !== null") && left.includes("last_comment_id"),
    left.slice(0, 140),
  );
}

// An IF whose expression already answers a boolean must use the boolean operator. Comparing that
// boolean, as a string, with "" under "equals" is false forever: pi:cancel fell through to the plan
// branch for exactly that reason and no running phase was ever stopped.
{
  const bad = [];
  for (const n of fw.nodes) {
    if (n.type !== "n8n-nodes-base.if") continue;
    for (const c of (((n.parameters || {}).conditions || {}).conditions || [])) {
      const left = String(c.leftValue || "");
      if (left.includes("===") && !(c.operator && c.operator.type === "boolean" && c.operator.operation === "true")) {
        bad.push(n.name);
      }
    }
  }
  ok("door: a boolean condition uses the boolean operator", bad.length === 0, bad.join(", "));
}

// A build or a supervise can be the first phase of a task — a PR that closes an issue nobody
// planned, a lost approval replayed — and neither chain carries a Prep node. The sync must make the
// tree first, or the phase dies on /work/<task>/clone (measured on PR 28, 2026-12-12).
for (const name of ["Sync build", "Sync supervise"]) {
  const n = fw.nodes.find((x) => x.name === name) || { parameters: {} };
  const cmd = String(n.parameters.command || "");
  ok(
    "door: " + name + " preps a task it has never seen",
    n.type === "n8n-nodes-base.ssh" && cmd.includes("pi-land prep") && cmd.includes("pi-land sync"),
    cmd.slice(0, 140),
  );
  // The guard must ask as pi-land: the login user cannot traverse the 0770 task dir, so a bare -d
  // always says "missing", prep runs, and prep refuses a clone that is already there.
  ok(
    "door: " + name + " asks pi-land whether the tree exists",
    simulate(name).stderr.includes("inspect -task 7 -item clone") &&
      !simulate(name).stderr.includes("prep ") && simulate(name, { answer: "no" }).stderr.includes("prep ") &&
      simulate(name, { failVerb: "inspect" }).status !== 0,
    cmd.slice(0, 160),
  );
}
// A supervise on a PR must sync the issue too: the specification lives in the issue thread, and a
// mention syncs pr.md only (measured on PR 28: the supervisor borrowed the repo's SPEC.md).
{
  const cmd = String((fw.nodes.find((x) => x.name === "Sync supervise") || { parameters: {} }).parameters.command || "");
  ok(
    "door: the supervisor reads the issue the PR closes",
    cmd.includes(`sync -task "$TASK" -n "$TASK"`),
    cmd.slice(-180),
  );
}

// 36. A merge cleans every linked issue before refreshing the page without a clone.
{
  const nodes = { Evento: { ...approvedIssue, number: 52, linked_issue: 7, linked_issues: [7, 9] } };
  const refresh = simulate("Refrescar wiki", { nodes });
  const calls = refresh.stderr.trim().split("\n");
  ok("door: clear each linked issue before refreshing with the PR and repo",
    refresh.status === 0 && calls.length === 3 &&
    calls[0] === "labels -repo-slug pablo/x -n 7 -action clear-factory" &&
    calls[1] === "labels -repo-slug pablo/x -n 9 -action clear-factory" &&
    calls[2].includes("wiki -refresh -pr 52 -task 7 -n 7 -phase merge") &&
    calls[2].includes("-forgejo") && calls[2].includes("-repo-slug pablo/x"), refresh.stderr);
  for (const failVerb of ["labels", "wiki"]) {
    ok("door: refresh exposes " + failVerb + " failure", simulate("Refrescar wiki", { nodes, failVerb }).status !== 0);
  }
  // A PUT of `{labels: []}` answers an empty array, which n8n turns into zero items: without the
  // flag the cleanup stops at the write and the refresh never runs.
  const writes = ["Guardar PR", "Guardar issue"].map((n) => fw.nodes.find((x) => x.name === n));
  ok(
    "door: the cleanup continues when the PUT answers no labels",
    writes.every((n) => n && n.alwaysOutputData === true),
    writes.filter((n) => !n || n.alwaysOutputData !== true).map((n) => (n ? n.name : "missing")).join(", "),
  );
}

// 36b. Every comment comes from the one pi-bot account, so the reader cannot tell the phases apart.
// The door names the role in each comment — the node's role, never the model's word — and no comment
// is posted anonymously.
{
  const command = (name) => String((fw.nodes.find((n) => n.name === name) || { parameters: {} }).parameters.command || "");
  for (const [name, role] of [
    ["Comentar plan", "planner"],
    ["Comentar spec", "planner"],
    ["Comentar review", "reviewer"],
    ["Comentar integrate", "integrator"],
    ["Comentar supervise", "supervisor"],
  ]) {
    const cmd = command(name);
    ok(
      "door: " + name + " names its role",
      cmd.includes("pi-land comment -role " + role),
      cmd.slice(0, 120),
    );
  }
  const silent = fw.nodes
    .filter((n) => String((n.parameters || {}).command || "").includes("pi-land comment"))
    .filter((n) => !/-role [a-z]+/.test(String(n.parameters.command)))
    .map((n) => n.name);
  ok("door: no comment is posted anonymously", silent.length === 0, silent.join(", "));
}

// 37. Both lost-event passes are bounded and single-item: one pull per cycle over the 20 most
// recent closed pull requests and the 20 open issues, and a pass with nothing to do still feeds
// the next one instead of ending the execution.
{
  const urlOf = (name) => String((rc.nodes.find((n) => n.name === name) || { parameters: {} }).parameters.url || "");
  const issues = urlOf("Issues pi:approved");
  const pulls = urlOf("PRs cerradas");
  ok("reconcile: the approved pass reads the open pi:approved issues, 20 at most",
    issues.includes("state=open") && issues.includes("labels=pi:approved") && issues.includes("limit=20"), issues);
  ok("reconcile: the merge pass reads the 20 most recent closed pull requests",
    pulls.includes("state=closed") && pulls.includes("limit=20"), pulls);
  const bounded = ["Issues pi:approved", "PRs cerradas"].map((name) => rc.nodes.find((n) => n.name === name));
  ok("reconcile: a list that came back empty does not end the pass", bounded.every((n) => n && n.alwaysOutputData === true));
}

// 38. The curator: nightly and on demand, only while the factory is idle. It exports the four
// durable pages to `wiki/` (a sibling of `work/`, which pi-run empties), runs one `curate` phase
// and publishes only the pages it wrote. It never comments, labels or decides.
{
  ok("curator: the workflow is factory · curator, with its stable id",
    cu.name === "factory · curator" && cu.id === "0Q2QHLGQI4jSGRhA" && cu.active === false);
  ok("curator: exactly one schedule and one manual trigger",
    cu.nodes.filter((n) => n.type === "n8n-nodes-base.scheduleTrigger").length === 1 &&
      cu.nodes.filter((n) => n.type === "n8n-nodes-base.manualTrigger").length === 1);
  const schedule = cu.nodes.find((n) => n.type === "n8n-nodes-base.scheduleTrigger") || { parameters: {} };
  const cron = (((schedule.parameters || {}).rule || {}).interval || [])[0] || {};
  ok("curator: the schedule is daily at 03:00", cron.field === "cronExpression" && cron.expression === "0 3 * * *", JSON.stringify(cron));

  const next = (name, branch = 0) => (((cu.connections[name] || {}).main || [])[branch] || []).map((c) => c.node);
  const feeders = (to) => Object.entries(cu.connections || {})
    .filter(([, v]) => (v.main || []).some((b) => (b || []).some((c) => c.node === to)))
    .map(([from]) => from);
  ok("curator: the schedule and the manual trigger share one merge point",
    next("Cada día 03:00").length === 1 && JSON.stringify(next("Cada día 03:00")) === JSON.stringify(next("A mano")),
    next("Cada día 03:00") + " | " + next("A mano"));

  const machine = cu.nodes.find((n) => n.name === "¿Corre algo?") || { parameters: {}, credentials: {} };
  ok("curator: the machine gate reads GET /runs with the coreapi credential",
    machine.type === "n8n-nodes-base.httpRequest" && machine.parameters.method === "GET" &&
      String(machine.parameters.url) === "http://192.168.18.24:8097/runs" &&
      machine.credentials.httpHeaderAuth.id === "uzzxCTxX2LVhKgVE",
    JSON.stringify(machine.parameters));

  const urlOf = (name) => String((cu.nodes.find((n) => n.name === name) || { parameters: {} }).parameters.url || "");
  ok("curator: the tracker gate reads the open pi:plan issues, 20 at most",
    urlOf("Issues pi:plan").includes("state=open") && urlOf("Issues pi:plan").includes("labels=pi:plan") && urlOf("Issues pi:plan").includes("limit=20"),
    urlOf("Issues pi:plan"));
  ok("curator: the tracker gate reads the open pi:approved issues, 20 at most",
    urlOf("Issues pi:approved").includes("state=open") && urlOf("Issues pi:approved").includes("labels=pi:approved") && urlOf("Issues pi:approved").includes("limit=20"),
    urlOf("Issues pi:approved"));

  ok("curator: a busy machine stops before the tracker gate",
    next("¿Libre?").length === 1 && next("¿Libre?")[0] === "Issues pi:plan" && next("¿Libre?", 1).length === 0,
    JSON.stringify(next("¿Libre?")));
  ok("curator: a busy tracker stops before the prep",
    next("¿Tranquilo?").length === 1 && next("¿Tranquilo?")[0] === "Prep" && next("¿Tranquilo?", 1).length === 0,
    JSON.stringify(next("¿Tranquilo?")));
  ok("curator: the one prep is reached only through the tracker gate",
    JSON.stringify(feeders("Prep")) === JSON.stringify(["¿Tranquilo?"]), feeders("Prep").join(", "));

  const sinCola = (plan, approved) => run(node("Sin cola", cu), {
    input: approved.map((v) => ({ json: v })),
    nodes: { "Issues pi:plan": plan.map((v) => ({ json: v })) },
  })[0].json;
  ok("curator: an empty tracker is idle", sinCola([], []).idle === true);
  ok("curator: the empty item an empty list emits is not an issue", sinCola([{}], [{}]).idle === true);
  ok("curator: an open pi:plan issue is busy", sinCola([{ number: 7, state: "open" }], []).idle === false);
  ok("curator: an open pi:approved issue is busy", sinCola([], [{ number: 7, state: "open" }]).idle === false);
  for (const [label, plan, approved] of [["plan", [{ message: "boom" }], []], ["approved", [], [{ message: "boom" }]]]) {
    ok("curator: an error body in the " + label + " list fails instead of reading empty", (() => {
      try { sinCola(plan, approved); return false; } catch (e) { return String(e.message).includes("boom"); }
    })());
  }

  const reach = (from) => {
    const seen = new Set();
    const q = [from];
    while (q.length) {
      const n = q.shift();
      if (seen.has(n)) continue;
      seen.add(n);
      for (const b of (((cu.connections[n] || {}).main) || [])) for (const c of b || []) q.push(c.node);
    }
    return seen;
  };
  const exportNode = cu.nodes.find((n) => n.name === "Exportar wiki") || { parameters: {} };
  const exportCmd = String(exportNode.parameters.command || "");
  ok("curator: the export targets wiki/, a sibling of work/",
    exportNode.type === "n8n-nodes-base.ssh" && exportCmd.includes("pi-land wiki -task curator -export wiki") && !exportCmd.includes("-export work"),
    exportCmd);
  ok("curator: the export runs before the run starts",
    reach("Exportar wiki").has("POST /runs (curate)") && !reach("POST /runs (curate)").has("Exportar wiki"));
  ok("curator: the export cannot be swallowed",
    exportCmd.startsWith("=set -eu") && !exportCmd.includes("||"), exportCmd);

  const prepCmd = String((cu.nodes.find((n) => n.name === "Prep") || { parameters: {} }).parameters.command || "");
  const repair = simulate("Prep", { workflow: cu });
  ok("curator: repair uses the trusted HTTP clone URL", repair.status === 0 &&
    repair.stderr.trim() === `prep -task curator -repo http://192.168.18.31:3000/${sandbox}.git -repair` &&
    simulate("Prep", { workflow: cu, failVerb: "prep" }).status !== 0, repair.stderr);
  // The clone is re-made every run: the curator reads the code, and a clone from the first night
  // describes a repository that no longer exists. -repair removes clone/ only, never work/ or wiki/.
  ok("curator: the prep re-clones every run",
    prepCmd.includes("pi-land prep -task curator -repo") &&
      prepCmd.includes("-repair") &&
      prepCmd.includes(`/${sandbox}.git'`),
    prepCmd);

  const body = (rows) => run(node("Cuerpo curate", cu), { input: [], nodes: { Roles: rows } })[0].json;
  const cbody = body([{ role: "curator", primary: "llamacpp/M" }]);
  // The server exposes no ":curator" preset (implementer, instruct, integrator, planner, reviewer,
  // supervisor only), so the curator runs the bare id and the role travels as --role.
  ok("curator: the client id is the curator's model, without an unsupported suffix",
    cbody.knobs.client_id === "llamacpp/M", cbody.knobs.client_id);
  ok("curator: the run is task curator, phase curate",
    cbody.stage === "task" && cbody.knobs.task === "curator" && cbody.knobs.phase === "curate" && cbody.knobs.role === "curator",
    JSON.stringify(cbody));
  ok("curator: the phase is capped at 3600 s", cbody.knobs.timeout === 3600, String(cbody.knobs.timeout));
  ok("curator: a missing curator row fails loudly", (() => {
    try { body([{ role: "planner", primary: "M" }]); return false; } catch (e) { return String(e.message).includes("curator"); }
  })());

  const guardar = (statusCode, out) => run(node("Guardar run", cu), { input: [{ json: { statusCode, body: out } }] })[0].json;
  ok("curator: an accepted run records its id", guardar(202, { id: "R1" }).run_id === "R1");
  ok("curator: a refused start fails the execution", (() => {
    try { guardar(409, { message: "busy" }); return false; } catch (e) { return String(e.message).includes("409"); }
  })());

  const wait = cu.nodes.find((n) => n.name === "Espera curate") || { parameters: {} };
  const sigue = (cu.nodes.find((n) => n.name === "¿Sigue?") || { parameters: {} }).parameters;
  const left = String((((sigue.conditions || {}).conditions || [])[0] || {}).leftValue || "");
  ok("curator: the poll waits 30 s and is capped at 90 minutes",
    wait.type === "n8n-nodes-base.wait" && Number(wait.parameters.amount) === 30 &&
      left.includes("$runIndex") && left.includes("180") && left.includes("'running'"),
    left);
  ok("curator: a failed or timed-out run names the run", (() => {
    try {
      run(node("Falló curate", cu), { input: [{ json: { state: "failed" } }], nodes: { "Guardar run": { run_id: "R1" } } });
      return false;
    } catch (e) { return String(e.message).includes("R1") && String(e.message).includes("failed"); }
  })());

  const pages = ["Architecture", "How to Run", "Decisions", "Glossary"];
  for (const page of pages) {
    const n = cu.nodes.find((x) => x.name === "Publicar " + page) || { parameters: {} };
    const cmd = String(n.parameters.command || "");
    const present = simulate(n.name, { workflow: cu });
    const absent = simulate(n.name, { workflow: cu, answer: "no" });
    ok("curator: " + page + " is guarded and published",
      present.stderr.includes("-item work/wiki/" + page + ".md") &&
      present.stderr.includes("-page " + page + " -file work/wiki/" + page + ".md") &&
      present.stdout.includes(page + " rc=0") && absent.stdout.includes(page + " absent") &&
      !absent.stderr.includes("-page") && simulate(n.name, { workflow: cu, failVerb: "wiki" }).status !== 0);
  }

  const resumen = (out) => run(node("Resumen", cu), {
    input: [],
    nodes: Object.fromEntries(Object.entries(out).map(([k, v]) => ["Publicar " + k, { stdout: v }])),
  })[0].json;
  const absentAll = Object.fromEntries(pages.map((p) => [p, p + " absent\n"]));
  const silent = resumen(absentAll);
  ok("curator: a run that writes no page ends green and says so",
    silent.published.length === 0 && silent.absent.length === 4 && silent.note.includes("wrote no page"), JSON.stringify(silent));
  ok("curator: the summary names the published pages",
    resumen(Object.assign({}, absentAll, { Architecture: "Architecture rc=0\n" })).published.join() === "Architecture");
  ok("curator: a page that failed to publish fails the execution", (() => {
    try { resumen(Object.assign({}, absentAll, { Decisions: "Decisions rc=2\n" })); return false; }
    catch (e) { return String(e.message).includes("Decisions"); }
  })());

  const writes = cu.nodes.filter((n) => {
    const p = n.parameters || {};
    const cmd = String(p.command || "");
    const url = String(p.url || "");
    return /pi-land\s+(comment|issue)/.test(cmd) ||
      url.includes("/labels") || url.includes("/comments") ||
      (p.method && !["GET", "POST"].includes(p.method)) ||
      (p.method === "POST" && !url.endsWith("/runs"));
  }).map((n) => n.name);
  const raw = fs.readFileSync(path.join(DIR, "core-curator.json"), "utf8");
  ok("curator: the workflow never comments, labels or decides",
    writes.length === 0 && !/"labels"\s*:/.test(raw) && !raw.includes("pi:needs-human") && !raw.includes("pi:cancel"),
    writes.join(", "));
}

if (fail) { console.error(`${fail} check(s) failed`); process.exit(1); }
console.log("all code-node checks pass");
