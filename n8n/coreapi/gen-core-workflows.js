// Emits the n8n workflow that drives coreapi. Run: node n8n/coreapi/gen-core-workflows.js
//
// Three sections, each opened by its own form: run a battery (Correr), watch one that somebody
// else started (Estado), and read the ranking by role (Informe). The browser cannot call the API
// before the workflow runs, so a section starts on an empty trigger and the real form arrives on
// the next page — the same two-step shape as the bench workflow.
const fs = require("node:fs");
const path = require("node:path");
const { forWorkflow, runTable, ESC, CSS_NUM, page } = require("../lib/workflow-nodes");

// N8N_OUT is where the build puts the artifact; running it by hand writes beside the source.
const out = process.env.N8N_OUT || __dirname;
// The instance's own Header Auth credential, bound by id so an import needs no rebinding.
const CRED = { httpHeaderAuth: { id: "uzzxCTxX2LVhKgVE", name: "N8N to CoreAPI" } };
const BASE = "http://192.168.18.24:8097";
const tableLocator = runTable("core_runs");

const { id, formTrigger, formPage, formEnd, http, wait, code, sticky, terminal } = forWorkflow({
  prefix: "coreapi",
  cred: CRED,
  formDescription: "Una ejecución a la vez: coreapi responde 409 si el host ya corre una batería.",
});

// One visual language for every completion page, shared with the bench workflow; coreapi adds the
// right-aligned numeric column its ranking tables use.
const CHROME = ESC + page(CSS_NUM);

// The six role groups the harness files a test under, plus `base` for a bare id. A client id
// carries its role as a suffix (`llamacpp/<model>:reviewer`); the model is the id without it.
const ROLES = ["planner", "implementer", "integrator", "reviewer", "supervisor", "cross", "base"];

// ---------------------------------------------------------------------------- run
const runX = 0;
const C = (s) => `Correr · ${s}`;
const runNodes = [
  sticky(C("nota"), [
    "LANZA una batería en el host de ejecución (coreapi, 8097).",
    "",
    "client id: lo que expone OmniRoute, con espacios y el sufijo de rol si toca",
    "  llamacpp/<modelo>            → rol base",
    "  llamacpp/<modelo>:reviewer   → rol reviewer (planner, implementer, integrator, supervisor, cross)",
    "",
    "tests: vacío = CORE; un nombre suelto es la sonda del día (t07); un rol es su suite.",
    "k: 1..3 (1 = sonda; 3 = la celda que se cita). note: obligatoria, es lo que la fila cita después.",
    "",
    "Una corrida a la vez; coreapi responde 409 mientras el host mide. El log y la fila quedan",
    "en el host: runs/<slug>/ y /var/lib/coreapi/runs/<id>/.",
  ].join("\n"), [runX, -460], 980, 400),
  formTrigger(C("inicio"), "Correr · paso 1 de 2",
    "<p>Pulsa <b>Continuar</b> para abrir el formulario de la batería.</p>", [runX, 0]),
  code(C("formulario"), `return [{ json: { fieldsJson: JSON.stringify([
  { fieldLabel: 'client id', fieldType: 'text', requiredField: true, placeholder: 'llamacpp/<modelo>[:rol]' },
  { fieldLabel: 'tests', fieldType: 'text', requiredField: false, placeholder: 'vacío = CORE; t07; o un rol (planner…)' },
  { fieldLabel: 'k', fieldType: 'number', requiredField: false, placeholder: '1..3 — 1 es sonda, 3 es la celda citada' },
  { fieldLabel: 'note', fieldType: 'text', requiredField: true, placeholder: 'baseline 2026-12-10 · qué cambió' },
  { fieldLabel: 'timeout (s)', fieldType: 'number', requiredField: false, placeholder: 'vacío = el límite del harness' },
]) } }];`, [runX + 200, 0]),
  formPage(C("paso"), "Correr · paso 2 de 2", [runX + 400, 0]),
  code(C("solicitud"), `const f = $('${C("paso")}').first().json;
const cid = String(f['client id'] || '').trim();
if (!cid) throw new Error('Sin client id');
const note = String(f.note || '').trim();
if (!note) throw new Error('Sin note: es lo que la fila cita después');
const knobs = { client_id: cid, note };
if (String(f.tests || '').trim()) { knobs.tests = String(f.tests).trim(); }
if (String(f.k || '').trim()) {
  const n = Number(f.k);
  if (!Number.isInteger(n) || n < 1 || n > 3) throw new Error('k es un entero de 1 a 3: ' + f.k);
  knobs.k = n;
}
if (String(f['timeout (s)'] || '').trim()) {
  const n = Number(f['timeout (s)']);
  if (!Number.isInteger(n) || n < 1) throw new Error('timeout debe ser un entero de segundos: ' + f['timeout (s)']);
  knobs.timeout = n;
}
return [{ json: { stage: 'core', knobs } }];`, [runX + 600, 0]),
  http(C("POST /runs"), `${BASE}/runs`, [runX + 800, 0], { method: "POST", body: "={{ JSON.stringify($json) }}" }),
  wait(C("espera"), 5, [runX + 1000, 0]),
  http(C("estado"), `=${BASE}/runs/{{ $('${C("POST /runs")}').item.json.id }}`, [runX + 1200, 0]),
  terminal(C("¿fin?"), [runX + 1400, 0]),
  http(C("log"), `=${BASE}/runs/{{ $('${C("POST /runs")}').item.json.id }}/log`, [runX + 1600, 0], {
    options: { pagination: { pagination: {
      paginationMode: "updateAParameterInEachRequest",
      parameters: { parameters: [{ type: "qs", name: "offset", value: "={{ $pageCount === 0 ? 0 : $response.body.next }}" }] },
      paginationCompleteWhen: "other",
      completeExpression: "={{ $response.body.eof === true }}",
    } } },
  }),
  code(C("fila"), `${CHROME}
const pages = $input.all();
const log = pages.map((p) => p.json.text || '').join('');
const run = $('${C("estado")}').first().json;
const sent = $('${C("solicitud")}').first().json;
const cid = sent.knobs.client_id;
const cut = cid.lastIndexOf(':');
const role = cut > 0 ? cid.slice(cut + 1) : 'base';
const model_id = cut > 0 ? cid.slice(0, cut) : cid;
const r = run.result || {};
const tail = log.length > 20000 ? log.slice(-20000) : log;
const counts = [['OK', r.ok], ['FAIL', r.fail], ['TIMEOUT', r.timeout], ['ERR_API', r.err_api], ['ERR_EVAL', r.err_eval], ['ABORT', r.abort], ['ROWS', r.rows]]
  .filter(([, v]) => v != null).map(([k, v]) => k + ' ' + v).join(' · ');
const html = STYLE + '<div class="wrap"><h2>' + esc(run.stage) + ' ' + chip(run.state) + '</h2>'
  + '<p class="sub">' + esc(model_id) + ' · ' + esc(role) + '</p>'
  + meta([['client id', '<code>' + esc(cid) + '</code>'], ['Run', '<code>' + esc(run.id) + '</code>'],
          ['Slug', '<code>' + esc(run.slug || '(sin slug)') + '</code>'], ['Duración', esc(run.duration_s) + ' s'],
          ['Creado', esc(run.created)]])
  + '<h3>Recuento</h3>' + card('verdict', '<pre>' + esc(run.verdict || run.error || '(sin veredicto)') + '</pre>'
      + (counts ? '<p class="sub">' + esc(counts) + '</p>' : ''))
  + '<h3>Log</h3><p class="sub">cola de ' + log.length + ' bytes</p><details><pre>' + esc(tail) + '</pre></details></div>';
return [{ json: {
  run_id: run.id, stage: run.stage, client_id: cid, role, model_id, state: run.state,
  ok: r.ok ?? null, fail: r.fail ?? null, timeout: r.timeout ?? null, err_api: r.err_api ?? null,
  err_eval: r.err_eval ?? null, abort: r.abort ?? null, rows: r.rows ?? null,
  verdict: run.verdict || run.error || '', duration_s: run.duration_s, slug: run.slug || '', created: run.created, html,
} }];`, [runX + 1800, 0]),
  {
    parameters: {
      resource: "row", operation: "insert",
      dataTableId: tableLocator,
      columns: {
        mappingMode: "defineBelow",
        value: {
          run_id: "={{ $json.run_id }}",
          stage: "={{ $json.stage }}",
          client_id: "={{ $json.client_id }}",
          role: "={{ $json.role }}",
          model_id: "={{ $json.model_id }}",
          state: "={{ $json.state }}",
          ok: "={{ $json.ok }}",
          fail: "={{ $json.fail }}",
          timeout: "={{ $json.timeout }}",
          err_api: "={{ $json.err_api }}",
          err_eval: "={{ $json.err_eval }}",
          abort: "={{ $json.abort }}",
          rows: "={{ $json.rows }}",
          verdict: "={{ $json.verdict }}",
          duration_s: "={{ $json.duration_s }}",
          slug: "={{ $json.slug }}",
          created: "={{ $json.created }}",
        },
      },
    },
    id: id(), name: C("registro"), type: "n8n-nodes-base.dataTable", typeVersion: 1.1, position: [runX + 2000, 0],
    // A missing table must not eat the page: the run happened and its folder is on the host.
    onError: "continueRegularOutput",
  },
  formEnd(C("fin"), "Batería terminada", `$('${C("fila")}').first().json.html`, [runX + 2200, 0]),
];
const runConnections = {
  [C("inicio")]: { main: [[{ node: C("formulario"), type: "main", index: 0 }]] },
  [C("formulario")]: { main: [[{ node: C("paso"), type: "main", index: 0 }]] },
  [C("paso")]: { main: [[{ node: C("solicitud"), type: "main", index: 0 }]] },
  [C("solicitud")]: { main: [[{ node: C("POST /runs"), type: "main", index: 0 }]] },
  [C("POST /runs")]: { main: [[{ node: C("espera"), type: "main", index: 0 }]] },
  [C("espera")]: { main: [[{ node: C("estado"), type: "main", index: 0 }]] },
  [C("estado")]: { main: [[{ node: C("¿fin?"), type: "main", index: 0 }]] },
  [C("¿fin?")]: { main: [[{ node: C("log"), type: "main", index: 0 }], [{ node: C("espera"), type: "main", index: 0 }]] },
  [C("log")]: { main: [[{ node: C("fila"), type: "main", index: 0 }]] },
  [C("fila")]: { main: [[{ node: C("registro"), type: "main", index: 0 }]] },
  [C("registro")]: { main: [[{ node: C("fin"), type: "main", index: 0 }]] },
};

// ---------------------------------------------------------------------------- observe
const obsX = 2800;
const W = (s) => `Estado · ${s}`;
const obsNodes = [
  sticky(W("nota"), [
    "MIRA una ejecución, sin lanzar nada: la lista sale de GET /runs del host.",
    "",
    "Sirve para una batería que no empezaste tú, o cuyo workflow ya no existe.",
    "El estado se lee al abrir la página; para ver avance, vuelve a abrirla.",
    "El log es la cola del fichero; 'eof' dice si la ejecución terminó.",
  ].join("\n"), [obsX, -460], 980, 300),
  formTrigger(W("inicio"), "Estado · paso 1 de 2",
    "<p>Pulsa <b>Continuar</b>: se listan las ejecuciones que el host guarda, incluida la que está midiendo ahora.</p>",
    [obsX, 0]),
  http(W("runs"), `${BASE}/runs`, [obsX + 220, 0], { onError: "continueRegularOutput" }),
  code(W("opciones"), `const r = $input.first().json;
const runs = Array.isArray(r.runs) ? [...r.runs].reverse() : [];
if (!runs.length) {
  throw new Error('coreapi no guarda ninguna ejecución' + (r.error ? ': ' + (r.error.message || JSON.stringify(r.error)) : ''));
}
const values = runs.map((run) => ({ option: run.id + ' — ' + run.stage + ' ' + run.state + (run.slug ? ' — ' + run.slug : '') }));
return [{ json: { runs, fieldsJson: JSON.stringify([
  { fieldLabel: 'Ejecución (id — etapa estado)', fieldType: 'dropdown', requiredField: true,
    fieldOptions: { values } },
]) } }];`, [obsX + 440, 0]),
  formPage(W("formulario"), "Estado · paso 2 de 2", [obsX + 660, 0]),
  code(W("criterio"), `const f = $('${W("formulario")}').first().json;
const runs = $('${W("opciones")}').first().json.runs;
const chosen = String(f['Ejecución (id — etapa estado)'] || '');
const picked = runs.find((r) => chosen && chosen.startsWith(r.id + ' — '));
if (!picked) throw new Error('Elige una ejecución de la lista');
return [{ json: { run_id: picked.id } }];`, [obsX + 880, 0]),
  http(W("run"), `=${BASE}/runs/{{ $('${W("criterio")}').item.json.run_id }}`, [obsX + 1100, 0], { onError: "continueRegularOutput" }),
  http(W("log"), `=${BASE}/runs/{{ $('${W("criterio")}').item.json.run_id }}/log?offset={{ ($('${W("run")}').first().json.log_bytes || 0) > 65536 ? $('${W("run")}').first().json.log_bytes - 65536 : 0 }}`,
    [obsX + 1320, 0], { onError: "continueRegularOutput" }),
  code(W("página"), `${CHROME}
const run = $('${W("run")}').first().json;
if (run.error) {
  return [{ json: { html: STYLE + '<div class="wrap"><h2>No se pudo leer la ejecución</h2><pre>'
    + esc(run.error.message || JSON.stringify(run.error)) + '</pre></div>' } }];
}
const logJson = $input.first().json;
const text = logJson.text || (logJson.error ? 'Log no legible: ' + (logJson.error.message || JSON.stringify(logJson.error)) : '');
const tail = text.length > 20000 ? text.slice(-20000) : text;
const r = run.result || {};
const counts = [['OK', r.ok], ['FAIL', r.fail], ['TIMEOUT', r.timeout], ['ERR_API', r.err_api], ['ERR_EVAL', r.err_eval], ['ABORT', r.abort], ['ROWS', r.rows]]
  .filter(([, v]) => v != null).map(([k, v]) => k + ' ' + v).join(' · ');
const open = run.state === 'queued' || run.state === 'running';
const html = STYLE + '<div class="wrap"><h2>' + esc(run.stage) + ' ' + chip(run.state) + '</h2>'
  + '<p class="sub">' + esc(run.slug || 'sin slug') + '</p>'
  + meta([['Run', '<code>' + esc(run.id) + '</code>'], ['Slug', '<code>' + esc(run.slug || '') + '</code>'],
          ['Creado', esc(run.created)], ['Duración', esc(run.duration_s) + ' s']])
  + '<h3>Recuento</h3>' + card(run.stage, '<pre>' + esc(run.verdict || run.error || (open ? 'en curso' : '(sin veredicto)')) + '</pre>'
      + (counts ? '<p class="sub">' + esc(counts) + '</p>' : ''))
  + '<h3>Log</h3><p class="sub">cola de ' + text.length + ' bytes</p><details open><pre>' + esc(tail) + '</pre></details></div>';
return [{ json: { html } }];`, [obsX + 1540, 0]),
  formEnd(W("fin"), "Estado de la ejecución", `$('${W("página")}').first().json.html`, [obsX + 1760, 0]),
];
const obsConnections = {
  [W("inicio")]: { main: [[{ node: W("runs"), type: "main", index: 0 }]] },
  [W("runs")]: { main: [[{ node: W("opciones"), type: "main", index: 0 }]] },
  [W("opciones")]: { main: [[{ node: W("formulario"), type: "main", index: 0 }]] },
  [W("formulario")]: { main: [[{ node: W("criterio"), type: "main", index: 0 }]] },
  [W("criterio")]: { main: [[{ node: W("run"), type: "main", index: 0 }]] },
  [W("run")]: { main: [[{ node: W("log"), type: "main", index: 0 }]] },
  [W("log")]: { main: [[{ node: W("página"), type: "main", index: 0 }]] },
  [W("página")]: { main: [[{ node: W("fin"), type: "main", index: 0 }]] },
};

// ---------------------------------------------------------------------------- report
const repX = 5600;
const R = (s) => `Informe · ${s}`;
const repNodes = [
  sticky(R("nota"), [
    "EL RANKING por rol: qué modelo sirve mejor cada grupo de tests.",
    "",
    "Lee la tabla core_runs (una fila por corrida). Si no existe todavía, la página lo dice y no",
    "inventa un ranking: crea la tabla con core_runs.csv, que trae las columnas.",
    "",
    "p_hat = OK / (rows − ERR_API − ERR_EVAL), agregado sobre corridas. Una celda con ≥3 corridas",
    "es publicable; con <3 se muestra igual y se marca. ERR_API y ERR_EVAL no son fallos del modelo.",
    "",
    "El ranking no decide: la admisión contra el incumbente (δ = 0.10) la firma una persona.",
  ].join("\n"), [repX, -460], 980, 400),
  formTrigger(R("inicio"), "Informe · paso 1 de 2",
    "<p>Pulsa <b>Continuar</b> para elegir el rol (o todos).</p>", [repX, 0]),
  code(R("formulario"), `return [{ json: { fieldsJson: JSON.stringify([
  { fieldLabel: 'rol', fieldType: 'dropdown', requiredField: false,
    fieldOptions: { values: ${JSON.stringify(ROLES)}.map((option) => ({ option })) } },
]) } }];`, [repX + 200, 0]),
  formPage(R("paso"), "Informe · paso 2 de 2", [repX + 400, 0]),
  code(R("criterio"), `const f = $('${R("paso")}').first().json;
return [{ json: { role: String(f.rol || '').trim() } }];`, [repX + 600, 0]),
  {
    parameters: {
      resource: "row", operation: "get",
      dataTableId: tableLocator,
      matchType: "anyCondition",
      filters: { conditions: [] },
      returnAll: true,
      orderBy: true, orderByColumn: "created", orderByDirection: "DESC",
    },
    id: id(), name: R("filas"), type: "n8n-nodes-base.dataTable", typeVersion: 1.1, position: [repX + 800, 0],
    // An empty table returns zero items, and a branch with zero items never reaches the Form
    // Ending: n8n then shows its own "response recorded" screen. One empty item keeps the page.
    alwaysOutputData: true,
    onError: "continueRegularOutput",
  },
  code(R("página"), `${CHROME}
const rows = $input.all().map((i) => i.json).filter((r) => r && r.run_id);
const crit = $('${R("criterio")}').first().json;
if (!rows.length) {
  return [{ json: { html: STYLE + '<div class="wrap"><h2>Sin medidas</h2>'
    + '<p class="miss">La tabla core_runs está vacía o no existe. Créala con <code>core_runs.csv</code> y '
    + 'deja que las corridas escriban sus filas; el ranking se calcula de ellas.</p></div>' } }];
}
// p_hat is the pass fraction over what was measured: a row whose tests are all ERR_API/ERR_EVAL
// measured nothing and does not enter the denominator, because that is the gateway, not the model.
const measured = (r) => Math.max(0, Number(r.rows || 0) - Number(r.err_api || 0) - Number(r.err_eval || 0));
const byRole = {};
for (const r of rows) {
  const role = String(r.role || 'base');
  if (crit.role && role !== crit.role) { continue; }
  const model = String(r.model_id || r.client_id || '(sin modelo)');
  byRole[role] = byRole[role] || {};
  const cell = byRole[role][model] = byRole[role][model] || { model, runs: 0, ok: 0, measured: 0 };
  const den = measured(r);
  if (den <= 0) { continue; }
  cell.runs += 1; cell.ok += Number(r.ok || 0); cell.measured += den;
}
const roles = Object.keys(byRole).sort();
if (!roles.length) {
  return [{ json: { html: STYLE + '<div class="wrap"><h2>Sin medidas para ' + esc(crit.role || 'ningún rol') + '</h2>'
    + '<p class="miss">Hay filas, pero ninguna con ese rol o con filas medidas.</p></div>' } }];
}
const ranked = (role) => Object.values(byRole[role])
  .filter((c) => c.runs > 0) // a cell whose rows were all ERR_API/ERR_EVAL measured nothing
  .map((c) => Object.assign({}, c, { p: c.measured > 0 ? c.ok / c.measured : null }))
  .sort((a, b) => ((b.p == null ? -1 : b.p) - (a.p == null ? -1 : a.p)) || (b.runs - a.runs) || a.model.localeCompare(b.model));
const pct = (p) => (p == null ? '—' : (p * 100).toFixed(1) + ' %');
const best = '<div class="grid">' + roles.map((role) => {
  const top = ranked(role)[0];
  if (!top || top.p == null) { return card(role, '<p class="miss">sin medidas</p>'); }
  return card(role, '<pre>' + esc(top.model) + '</pre><p class="sub">' + esc(pct(top.p)) + ' · ' + top.runs + ' corrida(s)'
    + (top.runs < 3 ? ' · <b>no publicable</b>' : '') + '</p>');
}).join('') + '</div>';
const tables = roles.map((role) => {
  const list = ranked(role);
  if (!list.length) { return ''; }
  const body = list.map((c, i) => '<tr><td>' + (i + 1) + '</td><td><code>' + esc(c.model) + '</code></td>'
    + '<td class="num">' + esc(pct(c.p)) + '</td><td class="num">' + c.runs + '</td>'
    + '<td class="num">' + c.ok + '/' + c.measured + '</td>'
    + '<td>' + (c.runs >= 3 ? 'publicable' : 'no publicable') + '</td></tr>').join('');
  return '<h3>' + esc(role) + '</h3><table><tr><th>#</th><th>Modelo</th><th class="num">p_hat</th><th class="num">Corridas</th>'
    + '<th class="num">OK/medido</th><th>Celda</th></tr>' + body + '</table>';
}).join('');
const html = STYLE + '<div class="wrap"><h2>Ranking por rol</h2>'
  + '<p class="sub">' + rows.length + ' corrida(s) · ' + roles.length + ' rol(es) · ' + (crit.role || 'todos') + '</p>'
  + '<h3>Mejores por rol</h3>' + best
  + '<h3>Ranking</h3>' + tables
  + '<p class="foot">p_hat = OK / (rows − ERR_API − ERR_EVAL), agregado sobre corridas. '
  + 'ERR_API y ERR_EVAL son el gateway y el evaluador, nunca el modelo. Una celda con menos de 3 '
  + 'corridas no es publicable; la admisión contra el incumbente la firma una persona.</p></div>';
return [{ json: { html } }];`, [repX + 1000, 0]),
  formEnd(R("fin"), "Ranking por rol", `$('${R("página")}').first().json.html`, [repX + 1200, 0]),
];
const repConnections = {
  [R("inicio")]: { main: [[{ node: R("formulario"), type: "main", index: 0 }]] },
  [R("formulario")]: { main: [[{ node: R("paso"), type: "main", index: 0 }]] },
  [R("paso")]: { main: [[{ node: R("criterio"), type: "main", index: 0 }]] },
  [R("criterio")]: { main: [[{ node: R("filas"), type: "main", index: 0 }]] },
  [R("filas")]: { main: [[{ node: R("página"), type: "main", index: 0 }]] },
  [R("página")]: { main: [[{ node: R("fin"), type: "main", index: 0 }]] },
};

// ---------------------------------------------------------------------------- emit
const nodes = [...runNodes, ...obsNodes, ...repNodes];
const connections = Object.assign({}, runConnections, obsConnections, repConnections);
const workflow = {
  id: "nuXU3h6q6rlg5JuF",
  name: "LLM eval · coreapi (correr, estado, informe por rol)",
  nodes,
  connections,
  settings: { executionOrder: "v1", binaryMode: "separate" },
  active: false,
};

fs.writeFileSync(path.join(out, "coreapi.json"), JSON.stringify(workflow, null, 2));

const names = new Set(nodes.map((n) => n.name));
const broken = [];
for (const [src, conn] of Object.entries(connections)) {
  if (!names.has(src)) broken.push(`source ${src}`);
  for (const branch of conn.main) for (const c of branch) if (!names.has(c.node)) broken.push(`${src} -> ${c.node}`);
}
if (broken.length) {
  console.error(`coreapi.json: BROKEN ${broken.join(", ")}`);
  process.exit(1);
}
const stickies = nodes.filter((n) => n.type.endsWith("stickyNote")).length;
console.log(`coreapi.json: ${nodes.length} nodes (${stickies} stickies), connections ok`);
