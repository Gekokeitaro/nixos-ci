// Emits the n8n workflow that drives benchapi. Run: node n8n/benchapi/gen-bench-workflows.js
//
// One workflow, five sections separated by sticky notes: bench, spec, ctx, a one-off stage, and
// the report page. Each section starts at its own Form Trigger, because n8n renders a form before
// the workflow runs — so an empty trigger continues into the calls that populate the real form
// (the "next form page"), and that page is where the knobs are chosen. A form dropdown cannot be
// filled live; this is the documented way around it.
//
// Records live in an n8n data table, not Postgres yet. Logs stay on the host, in benchapi's run
// folder, which is the cache the report links back to by run id.
const fs = require("node:fs");
const path = require("node:path");
const { forWorkflow, runTable, ESC, page } = require("../lib/workflow-nodes");

// N8N_OUT is where the build puts the artifact; running it by hand writes beside the source.
const out = process.env.N8N_OUT || __dirname;
// The instance's own Header Auth credential, bound by id so an import needs no rebinding: n8n
// looks credentials up by id and only shows the name. `N8N to BenchAPI` holds
// `Authorization: Bearer <token>`, the `Bearer ` prefix included.
const CRED = { httpHeaderAuth: { id: "1a30QVi9asSmSrTR", name: "N8N to BenchAPI" } };
const BASE = "http://192.168.18.11:8098";
const tableLocator = runTable("bench_runs");

// ---------------------------------------------------------------------------- node constructors

const { id, formTrigger, formPage, formEnd, http, wait, code, sticky, terminal } = forWorkflow({
  prefix: "benchapi",
  cred: CRED,
  formDescription: "Una ejecución a la vez: benchapi responde 409 si el host ya mide.",
});

// ---------------------------------------------------------------------------- shared code

// Reads either the catalog or the reason it could not be read. The HTTP node is set to continue on
// failure, so a missing config still renders the form (with the path field and no dropdown) instead
// of killing the page.
const OPTIONS_CODE = (fieldsJs) => `const r = $input.first().json;
const models = Array.isArray(r.models) ? r.models : [];
const fields = (${fieldsJs.replace(/;\s*$/, "")})(models);
return [{ json: { models, fieldsJson: JSON.stringify(fields), catalogError: r.error || null } }];`;

// Resolves what to measure: an explicit GGUF path wins, otherwise the model id is looked up in the
// catalog. benchapi takes a path, always.
const MODEL_JS = `const f = $('__FORM__').first().json;
const models = $('__OPTIONS__').first().json.models;
const typed = String(f['GGUF (ruta)'] || '').trim();
const picked = models.find((m) => m.id === f['Modelo (.nix)']);
const model = typed ? (typed.startsWith('/') ? typed : '/models/' + typed) : ((picked && picked.path) || '');
if (!model) throw new Error('Sin modelo: elige uno servido o escribe la ruta de un GGUF dentro de /models');`;

// The completion-page chrome is shared; the bench page needs no extra rule.
// rss-ladder.sh emits one pass per arm, extending only the final depth.
function retrievalProof(tables, knobs) {
  if (!knobs || knobs.probe !== "retrieval") return false;
  const { depths = [4096, 8192, 16384], arms = "none ngram", turns = 0, turn = 16, common } = knobs;
  const ctx = Number(/(?:^|\s)(?:-c|--ctx-size)\s+(32768|49152|65536)(?:\s|$)/.exec(common)?.[1]);
  if (!ctx || !Array.isArray(depths) || !depths.length || typeof arms !== "string" ||
      !Number.isSafeInteger(turns) || turns < 0 || !Number.isSafeInteger(turn) || turn < 1) return false;
  const names = arms.trim().split(/\s+/);
  const { evidence, guard } = tables;
  if (evidence.length !== names.length * (depths.length + turns) ||
      (guard && (guard.probe !== "retrieval" || guard.window !== ctx))) return false;
  const positive = n => Number.isSafeInteger(n) && n > 0;
  let i = 0;
  for (const arm of names) {
    for (const [j, depth] of depths.entries()) {
      let previous = 0, key;
      const last = j === depths.length - 1 ? turns : 0;
      for (let t = 0; t <= last; t++) {
        const r = evidence[i++];
        if (!arm || !positive(depth) || r?.arm !== arm || r.depth !== depth || r.turn !== t ||
            r.kind !== "retrieval" || r.verified !== true || r.failure || r.served_ctx !== ctx ||
            !positive(r.input_tokens) || r.input_tokens < depth || r.input_tokens <= previous ||
            r.input_tokens + turn >= ctx || !positive(r.completion_tokens) || r.completion_tokens > turn ||
            typeof r.expected !== "string" || !/^[1-9]\d{5}$/.test(r.expected) || r.answer !== r.expected ||
            (t && key !== r.expected) || !positive(r.rss) || !positive(r.hwm) || !positive(r.memavail)) return false;
        key = r.expected;
        previous = r.input_tokens;
      }
    }
  }
  return true;
}

const CHROME = ESC + page() + `
${retrievalProof}
function ladderEvidence(state, tables, id, knobs) {
  const rows = tables?.evidence;
  if (!Array.isArray(rows) || !rows.length) return '';
  const verified = state === 'done' && retrievalProof(tables, knobs);
  const keys = ['arm', 'kind', 'depth', 'served_ctx', 'turn', 'input_tokens', 'completion_tokens',
    'answer', 'expected', 'encoding', 'verified', 'rss', 'rss_delta', 'hwm', 'memavail'];
  const base = new Map();
  return '<h3>Ladder · ' + esc(id) + '</h3>' + (verified ? '<p>Retrieval verified</p>' : '')
    + '<table><tr>' + keys.map(k => '<th>' + k + '</th>').join('') + '</tr>'
    + rows.map(r => {
      if (!r) return '';
      const key = [r.arm, r.kind, r.depth].join('/');
      if (r.turn === 0) base.set(key, r.rss);
      const delta = base.has(key) ? r.rss - base.get(key) : '';
      return '<tr>' + keys.map(k => '<td>' + esc(k === 'rss_delta' ? delta : r[k]) + '</td>').join('') + '</tr>';
    }).join('') + '</table>';
}`;

// ---------------------------------------------------------------------------- one stage section

// Embedded in both request paths, immediately before POST /runs. Mirrors benchapi/ladder.go.
function guardLadder(request) {
  if (request.stage !== "ladder") return request;
  const k = request.knobs;
  const { depths = [16384], common = "", arms = "", turn = 16, turns = 0 } = k;
  if (!Array.isArray(depths) || !depths.length || !depths.every(d => Number.isSafeInteger(d) && d > 0))
    throw new Error("Supply positive integer depths");
  const depth = Math.max(...depths);
  if (typeof common !== "string" || typeof arms !== "string" ||
      (/(?:^|\s)(?:-mmu?(?==|\s|$)|--mmproj)/i.test(common) && /dflash/i.test(common + " " + arms)))
    throw new Error("Keep DFlash separate from the projector");
  if (k.probe !== undefined && !["image", "retrieval"].includes(k.probe))
    throw new Error("Choose image or retrieval");
  if (depth > 16384) {
    const steps = [32768, 49152, 61440];
    const i = steps.indexOf(depth);
    if (i < 0 || depths.length !== 1 || k.previous_depth !== steps[i - 1] || k.probe === "image")
      throw new Error("Request one depth in order: 32768, 49152, 61440; supply previous_depth after the first");
    k.probe = "retrieval";
  } else if (k.previous_depth !== undefined) {
    throw new Error("previous_depth requires a finalist");
  }
  if (!k.probe && k.fit_mib === undefined) return request;
  if (!Number.isInteger(k.fit_mib) || k.fit_mib < 1 || k.fit_mib > 14336)
    throw new Error("fit_mib must be 1..14336");
  const allowed = ["none", "mtp", "ngram", "ngram128", "mtp-ngram", "dspark", "dflash", "draft-simple"];
  if (k.arms !== undefined && !arms.trim().split(/\s+/).every(a => allowed.includes(a)))
    throw new Error("Unknown ladder arm");
  let ctx, projector;
  const flags = common.trim().split(/\s+/);
  for (let i = 0; i < flags.length; i += 2) {
    const value = flags[i + 1];
    if (["--ctx-size", "-c"].includes(flags[i]) && !ctx && ["32768", "49152", "65536"].includes(value))
      ctx = Number(value);
    else if (flags[i] === "--mmproj" && !projector && /^\/models\/[\w][\w.-]*\/[\w][\w.-]*\.gguf$/.test(value))
      projector = value;
    else throw new Error("Use --ctx-size 32768, 49152 or 65536 and optional --mmproj /models/folder/file.gguf");
  }
  if ((k.probe === "image" && !projector) || (projector && arms !== "none"))
    throw new Error("Image requires --mmproj; use arms none with a projector");
  const overhead = k.probe === "image" ? 2048 : 256;
  if (!ctx || !Number.isInteger(turn) || !Number.isInteger(turns) || turn < 1 || turns < 0 ||
      depth + turn + 256 * turns + 255 + overhead >= ctx)
    throw new Error("Insufficient window headroom or invalid turn count");
  return request;
}

function stageSection({ prefix, title, stageJs, fieldsJs, minutes, note, columnX }) {
  const n = (s) => `${prefix} · ${s}`;
  const y = 0;
  const nodes = [
    sticky(`${prefix} · nota`, note, [columnX, y - 420], 980, 380),
    formTrigger(n("inicio"), `${title} · paso 1 de 2`,
      `<p>Pulsa <b>Continuar</b>: se consulta qué modelos sirve el host y la página siguiente los ofrece en un desplegable.</p>`,
      [columnX, y]),
    http(n("catalogo"), `${BASE}/models`, [columnX + 220, y], { onError: "continueRegularOutput" }),
    code(n("opciones"), OPTIONS_CODE(fieldsJs), [columnX + 440, y]),
    formPage(n("formulario"), `${title} · paso 2 de 2`, [columnX + 660, y]),
    code(n("solicitud"), `const models = $('${n("opciones")}').first().json.models;\n${MODEL_JS.replace("__FORM__", n("formulario")).replace("__OPTIONS__", n("opciones"))}\nreturn [{ json: { stage: (${stageJs})(f), model, knobs: (${stageJs})(f) && f.__knobs ? f.__knobs : {} } }];`, [columnX + 880, y]),
    http(n("POST /runs"), `${BASE}/runs`, [columnX + 1100, y], { method: "POST", body: "={{ JSON.stringify($json) }}" }),
    wait(n("espera"), minutes, [columnX + 1320, y]),
    http(n("estado"), `=${BASE}/runs/{{ $('${n("POST /runs")}').item.json.id }}`, [columnX + 1540, y]),
    terminal(n("¿fin?"), [columnX + 1760, y]),
    http(n("log"), `=${BASE}/runs/{{ $('${n("POST /runs")}').item.json.id }}/log`, [columnX + 1980, y], {
      options: { pagination: { pagination: {
        paginationMode: "updateAParameterInEachRequest",
        parameters: { parameters: [{ type: "qs", name: "offset", value: "={{ $pageCount === 0 ? 0 : $response.body.next }}" }] },
        paginationCompleteWhen: "other",
        completeExpression: "={{ $response.body.eof === true }}",
      } } },
    }),
    code(n("fila"), `${CHROME}
const pages = $input.all();
const log = pages.map((p) => p.json.text || '').join('');
const run = $('${n("estado")}').first().json;
const request = $('${n("solicitud")}').first().json;
const sent = request.stage === 'ladder' ? $('${n("validate")}').first().json : request;
const tail = log.length > 20000 ? log.slice(-20000) : log;
const result = run.result ? JSON.stringify(run.result, null, 2) : '';
const html = STYLE + '<div class="wrap"><h2>' + esc(run.stage) + ' ' + chip(run.state) + '</h2>'
  + '<p class="sub">' + esc(String(sent.model).split('/').pop()) + '</p>'
  + meta([['Modelo', '<code>' + esc(sent.model) + '</code>'], ['Run', '<code>' + esc(run.id) + '</code>'],
          ['Duración', esc(run.duration_s) + ' s']])
  + '<h3>Veredicto</h3>' + card(run.stage, '<pre>' + esc(run.verdict || run.error || '(sin veredicto)') + '</pre>')
  + (result ? '<h3>Resultado</h3>' + card('result', '<pre>' + esc(result) + '</pre>') : '')
  + (run.stage === 'ladder' ? ladderEvidence(run.state, run.tables, run.id, sent.knobs) : '')
  + '<h3>Log</h3><p class="sub">cola de ' + log.length + ' bytes</p>'
  + '<details><pre>' + esc(tail) + '</pre></details></div>';
return [{ json: {
  run_id: run.id, stage: run.stage, model_id: $('${n("opciones")}').first().json.models.find((m) => m.path === sent.model)?.id || '',
  gguf: sent.model, knobs: JSON.stringify(sent.knobs || {}), state: run.state,
  verdict: run.verdict || run.error || '', result, duration_s: run.duration_s, created: run.created,
  // The sidecar is what carries the flags per row (battery args, spec_flags, ceiling winners):
  // copied into the record so the report can name a preset without a call to the host for each run.
  tables: run.tables ? JSON.stringify(run.tables) : '', html,
} }];`, [columnX + 2200, y]),
    {
      parameters: {
        resource: "row", operation: "insert",
        dataTableId: tableLocator,
        // Named one by one: the row also carries the page's html, which is not a column and must
        // not reach the table.
        columns: {
          mappingMode: "defineBelow",
          value: {
            run_id: "={{ $json.run_id }}",
            stage: "={{ $json.stage }}",
            model_id: "={{ $json.model_id }}",
            gguf: "={{ $json.gguf }}",
            knobs: "={{ $json.knobs }}",
            state: "={{ $json.state }}",
            verdict: "={{ $json.verdict }}",
            result: "={{ $json.result }}",
            tables: "={{ $json.tables }}",
            duration_s: "={{ $json.duration_s }}",
            created: "={{ $json.created }}",
          },
        },
      },
      id: id(), name: n("registro"), type: "n8n-nodes-base.dataTable", typeVersion: 1.1, position: [columnX + 2420, y],
      // A missing table must not eat the page: the run happened and its evidence is on the host.
      onError: "continueRegularOutput",
    },
    formEnd(n("fin"), `${title} · resultado`, `$('${n("fila")}').first().json.html`, [columnX + 2640, y]),
  ];
  const connections = {
    [n("inicio")]: { main: [[{ node: n("catalogo"), type: "main", index: 0 }]] },
    [n("catalogo")]: { main: [[{ node: n("opciones"), type: "main", index: 0 }]] },
    [n("opciones")]: { main: [[{ node: n("formulario"), type: "main", index: 0 }]] },
    [n("formulario")]: { main: [[{ node: n("solicitud"), type: "main", index: 0 }]] },
    [n("solicitud")]: { main: [[{ node: n("POST /runs"), type: "main", index: 0 }]] },
    [n("POST /runs")]: { main: [[{ node: n("espera"), type: "main", index: 0 }]] },
    [n("espera")]: { main: [[{ node: n("estado"), type: "main", index: 0 }]] },
    [n("estado")]: { main: [[{ node: n("¿fin?"), type: "main", index: 0 }]] },
    [n("¿fin?")]: { main: [[{ node: n("log"), type: "main", index: 0 }], [{ node: n("espera"), type: "main", index: 0 }]] },
    [n("log")]: { main: [[{ node: n("fila"), type: "main", index: 0 }]] },
    [n("fila")]: { main: [[{ node: n("registro"), type: "main", index: 0 }]] },
    [n("registro")]: { main: [[{ node: n("fin"), type: "main", index: 0 }]] },
  };
  if (prefix === "Ctx" || prefix === "One") {
    nodes.push(code(n("validate"), `return [{ json: (${guardLadder})($input.first().json) }];`, [columnX + 990, y + 180]));
    connections[n("validate")] = connections[n("solicitud")];
    connections[n("solicitud")] = { main: [[{ node: n("validate"), type: "main", index: 0 }]] };
  }
  return { nodes, connections };
}

// ---------------------------------------------------------------------------- bench

const MODEL_OPTIONS = `models.filter((m) => m.path).map((m) => ({ option: m.id + ' — ' + m.path.split('/').pop() }))`;

const benchFields = `(models) => [
  ...(models.length ? [{ fieldLabel: 'Modelo (.nix)', fieldType: 'dropdown', requiredField: false,
    fieldOptions: { values: ${MODEL_OPTIONS} } }] : []),
  { fieldLabel: 'GGUF (ruta)', requiredField: false, placeholder: '/models/<carpeta>/<fichero>.gguf' },
  { fieldLabel: 'device', requiredField: false, defaultValue: 'ROCm0' },
  { fieldLabel: 'load_mode', requiredField: false, defaultValue: 'auto' },
  { fieldLabel: 'threads', fieldType: 'number', requiredField: false, placeholder: 'vacío = 1; usa los hilos con los que sirve el servidor (8)' },
];`;


const specFields = `(models) => [
  ...(models.length ? [{ fieldLabel: 'Modelo (.nix)', fieldType: 'dropdown', requiredField: false,
    fieldOptions: { values: ${MODEL_OPTIONS} } }] : []),
  { fieldLabel: 'GGUF (ruta)', requiredField: false, placeholder: '/models/<carpeta>/<fichero>.gguf' },
  { fieldLabel: 'probe arms', requiredField: false, placeholder: 'vacío = grid de aceptación' },
  { fieldLabel: 'phases', requiredField: false, placeholder: 'vacío = grid completo; p. ej. types nmax, o ngram, o mix' },
  { fieldLabel: 'refine axis', requiredField: false, placeholder: 'p. ej. temp — no junto a phases' },
];`;

const ctxFields = `(models) => [
  ...(models.length ? [{ fieldLabel: 'Modelo (.nix)', fieldType: 'dropdown', requiredField: false,
    fieldOptions: { values: ${MODEL_OPTIONS} } }] : []),
  { fieldLabel: 'GGUF (ruta)', requiredField: false, placeholder: '/models/<carpeta>/<fichero>.gguf' },
  { fieldLabel: 'ceiling', fieldType: 'number', requiredField: false, defaultValue: 65536 },
  { fieldLabel: 'budget_mib', fieldType: 'number', requiredField: false },
  { fieldLabel: 'depths', placeholder: '8192 16384 or one finalist: 32768, then 49152, then 61440' },
  { fieldLabel: 'probe', fieldType: 'dropdown', fieldOptions: { values: [{ option: 'image' }, { option: 'retrieval' }] } },
  { fieldLabel: 'fit_mib', fieldType: 'number', placeholder: '1..14336 (2 GiB reserve)' },
  { fieldLabel: 'previous_depth', fieldType: 'number', placeholder: '32768 for 49152; 49152 for 61440' },
  { fieldLabel: 'common', placeholder: '--ctx-size 32768 --mmproj /models/m/mmproj.gguf' },
  { fieldLabel: 'arms', placeholder: 'none with --mmproj' },
  { fieldLabel: 'turn', fieldType: 'number', placeholder: 'Output tokens (16)' },
  { fieldLabel: 'turns', fieldType: 'number', placeholder: 'Extra turns (0)' },
];`;

const oneFields = `(models) => [
  ...(models.length ? [{ fieldLabel: 'Modelo (.nix)', fieldType: 'dropdown', requiredField: false,
    fieldOptions: { values: ${MODEL_OPTIONS} } }] : []),
  { fieldLabel: 'GGUF (ruta)', requiredField: false, placeholder: '/models/<carpeta>/<fichero>.gguf' },
  { fieldLabel: 'stage', fieldType: 'dropdown', requiredField: true,
    fieldOptions: { values: ['battery', 'mtp-head', 'ceiling', 'ladder', 'probe', 'spec-grid'].map((option) => ({ option })) } },
  { fieldLabel: 'knobs (JSON)', requiredField: false, placeholder: '{"ceiling":65536,"step":8192}' },
];`;

// The request Code node is per section: the body depends on which fields the form carried.
function requestCode(prefix, body) {
  const form = `${prefix} · formulario`;
  const opts = `${prefix} · opciones`;
  return `const f = $('${form}').first().json;
const models = $('${opts}').first().json.models;
const typed = String(f['GGUF (ruta)'] || '').trim();
const chosen = String(f['Modelo (.nix)'] || '');
const picked = models.find((m) => chosen && chosen.startsWith(m.id + ' — '));
const model = typed ? (typed.startsWith('/') ? typed : '/models/' + typed) : ((picked && picked.path) || '');
if (!model) throw new Error('Sin modelo: elige uno servido o escribe la ruta de un GGUF dentro de /models');
if (!/\\.gguf$/i.test(model)) throw new Error('La ruta debe nombrar el fichero .gguf, no solo la carpeta: ' + model);
${body}`;
}

const nodes = [];
const connections = {};

function addSection(section) {
  nodes.push(...section.nodes);
  Object.assign(connections, section.connections);
}

addSection(stageSection({
  prefix: "Bench", title: "Bench · batería base", columnX: 0, minutes: 2,
  fieldsJs: benchFields,
  stageJs: "(f) => 'battery'",
  note: [
    "BENCH mide un GGUF y nada más: pp/tg por -b/-ub, profundidad y VmHWM del proceso.",
    "",
    "ORDEN DEL CICLO: bench → crear o ajustar el .nix → deploy → actualizar OmniRoute → spec → ctx.",
    "Después de bench sabes el quant y el .nix; spec y ctx se miden ya sobre el modelo servido.",
    "",
    "El desplegable sale de GET /models (benchapi lee el config de llama-swap): id → fichero.",
    "Si el GGUF aún no está en ningún .nix, escribe su ruta en el segundo campo.",
    "",
    "THREADS: vacío = 1, la convención del instrumento. Si el cmd del servidor no lleva -t,",
    "el servidor sirve con 8 y el par -b/-ub puede invertirse: pon 8 para re-correr la rejilla ahí.",
    "",
    "LÍMITES: 16 GiB de memoria del proceso, suelo de 32k y techo de 64k en este ciclo.",
    "Una ejecución a la vez; un deploy reinicia llama-swap, nunca durante una medida.",
  ].join("\n"),
}));

addSection(stageSection({
  prefix: "Spec", title: "Spec · sonda y grid", columnX: 3400, minutes: 5,
  fieldsJs: specFields,
  stageJs: "(f) => 'probe'",
  note: [
    "SPEC, dos pasos y en este orden:",
    "1) probe (spec-log-probe.sh): qué reserva cada camino especulativo. Sin esto, un grid puede no caber.",
    "2) grid (spec-bench.sh): aceptación y velocidad por camino; 'refine axis' da una vuelta alrededor del ganador.",
    "",
    "phases (types, nmax, pmin, ngram, mix) son atajos del script para acotar: el grid completo es el default.",
    "phases y refine axis no van juntos, ni phases con probe arms; benchapi devuelve 400 y la página lo dice.",
    "",
    "DEPENDENCIA: el ganador se sirve cambiando el .nix (--spec-*) y desplegando; esta ejecución mide, no sirve.",
    "El veredicto del probe y el del grid son líneas distintas: no se promedian.",
  ].join("\n"),
}));

addSection(stageSection({
  prefix: "Ctx", title: "Ctx · techo y escalera", columnX: 6800, minutes: 5,
  fieldsJs: ctxFields,
  stageJs: "(f) => 'ceiling'",
  note: [
    "CTX, al final: la ventana y la profundidad dependen del quant y del spec ya elegidos.",
    "Techo de política de este ciclo: 65536 tokens (el 64k que hace rentable un quant mayor).",
    "1) ceiling (ctx-ceiling.sh): la ventana más ancha que cabe en el presupuesto.",
    "2) ladder (rss-ladder.sh): la profundidad que llena esa ventana sin pasar de 16 GiB.",
    "El ceiling decide el --ctx-size del .nix; la escalera se mide con ese ctx ya desplegado.",
  ].join("\n"),
}));

addSection(stageSection({
  prefix: "One", title: "Prueba suelta", columnX: 10200, minutes: 2,
  fieldsJs: oneFields,
  stageJs: "(f) => f.stage",
  note: [
    "UNA PRUEBA SUELTA: cualquier stage con sus knobs, para descartar configuraciones sin el ciclo.",
    "knobs por stage (los únicos que existen; uno desconocido es 400 antes de arrancar):",
    "  battery    device, load_mode, threads",
    "  mtp-head   (ninguno: responde embedded | absent | error)",
    "  ceiling    budget_mib, reserve_mib, floor, ceiling, step, arms, health",
    "  ladder     arms, depths, cache, turns, turn, probe, common, fit_mib, previous_depth",
    "  probe      arms",
    "  spec-grid  axis, phase",
    "",
    "No es una medición de la celda: sirve para descartar. Lo que se cita se mide con su workflow.",
  ].join("\n"),
}));

// The request node of each section needs its own body: replace the generic one after the fact.
const bodies = {
  // battery's knobs are the optional fields; an empty answer is left out, not set to "".
  "Bench": `const knobs = {};
if (String(f.device || '').trim()) { knobs.device = String(f.device).trim(); }
if (String(f.load_mode || '').trim()) { knobs.load_mode = String(f.load_mode).trim(); }
if (String(f.threads || '').trim()) {
  const n = Number(f.threads);
  if (!Number.isInteger(n) || n < 1) { throw new Error('threads debe ser un entero positivo: ' + f.threads); }
  knobs.threads = n;
}
return [{ json: { stage: 'battery', model, knobs } }];`,
  "Spec": `const knobs = {};
const arms = String(f['probe arms'] || '').trim();
const axis = String(f['refine axis'] || '').trim();
const phases = String(f.phases || '').trim() ? String(f.phases).trim().split(/[ ,]+/).filter(Boolean) : [];
if (arms && phases.length) { throw new Error('probe arms y phases no van juntos: el probe mide memoria, las fases son del grid'); }
if (axis && phases.length) { throw new Error('refine axis y phases no van juntos: elige una vuelta o unas fases'); }
if (arms) { if (axis) throw new Error('Choose probe arms or a refine axis, not both'); knobs.arms = arms.split(/[\\s,]+/).filter(Boolean); if (!knobs.arms.length) throw new Error('Supply at least one probe arm'); }
if (axis) { knobs.axis = axis; }
if (phases.length) { knobs.phase = phases; }
return [{ json: { stage: arms ? 'probe' : 'spec-grid', model, knobs } }];`,
  "Ctx": `const knobs = {};
for (const key of ['probe', 'common', 'arms']) {
  if (String(f[key] ?? '').trim()) knobs[key] = String(f[key]).trim();
}
for (const key of ['fit_mib', 'previous_depth', 'turn', 'turns']) {
  if (String(f[key] ?? '').trim()) knobs[key] = Number(f[key]);
}
if (String(f.depths ?? '').trim()) {
  knobs.depths = String(f.depths).split(/[ ,]+/).filter(Boolean).map(Number);
} else if (!Object.keys(knobs).length) {
  knobs.ceiling = Number(String(f.ceiling || '65536').trim() || 65536);
  if (String(f.budget_mib || '').trim()) { knobs.budget_mib = Number(f.budget_mib); }
}
return [{ json: { stage: 'ceiling' in knobs ? 'ceiling' : 'ladder', model, knobs } }];`,
  "One": `let knobs = {};
const raw = String(f['knobs (JSON)'] || '').trim();
if (raw) { try { knobs = JSON.parse(raw); } catch (e) { throw new Error('knobs no es JSON válido: ' + e.message); } }
if (!f.stage) { throw new Error('Elige un stage'); }
return [{ json: { stage: f.stage, model, knobs } }];`,
};

// Rewrite the placeholder request nodes the section builder left, one per prefix.
for (const node of nodes) {
  for (const [prefix, body] of Object.entries(bodies)) {
    if (node.name === `${prefix} · solicitud`) {
      node.parameters.jsCode = requestCode(prefix, body);
    }
  }
}


// ---------------------------------------------------------------------------- observe

// Read-only: it never starts a run, so it works for a run started by someone else — or by a
// workflow whose n8n execution is gone. The store is the whole answer here; the data table is
// not consulted, so a run that no workflow recorded is still visible.
const observeX = 16400;
const O = (s) => `Estado · ${s}`;
const observeNodes = [
  sticky(O("nota"), [
    "MIRA lo que benchapi está midiendo, sin lanzar nada.",
    "",
    "Sirve para una ejecución que no empezaste tú, o una cuyo workflow ya no existe:",
    "la lista sale de GET /runs (el store del host), no de la tabla del registro.",
    "",
    "El estado se lee al abrir la página: para ver avance, vuelve a abrirla.",
    "El log es la cola del fichero del host; 'eof' dice si la ejecución ya terminó.",
  ].join("\n"), [observeX, -420], 980, 300),
  formTrigger(O("inicio"), "Estado · paso 1 de 2",
    "<p>Pulsa <b>Continuar</b>: se listan las ejecuciones que el host guarda, incluida la que está midiendo ahora, la lanzara quien la lanzara.</p>",
    [observeX, 0]),
  http(O("runs"), `${BASE}/runs`, [observeX + 220, 0], { onError: "continueRegularOutput" }),
  code(O("opciones"), `const r = $input.first().json;
const runs = Array.isArray(r.runs) ? [...r.runs].reverse() : [];
if (!runs.length) {
  throw new Error('benchapi no guarda ninguna ejecución' + (r.error ? ': ' + (r.error.message || JSON.stringify(r.error)) : ''));
}
// Newest first: that is the run someone comes here to watch.
const values = runs.map((run) => ({ option: run.id + ' — ' + run.stage + ' ' + run.state }));
return [{ json: { runs, fieldsJson: JSON.stringify([
  { fieldLabel: 'Ejecución (id — etapa estado — fichero)', fieldType: 'dropdown', requiredField: true,
    fieldOptions: { values } },
]) } }];`, [observeX + 440, 0]),
  formPage(O("formulario"), "Estado · paso 2 de 2", [observeX + 660, 0]),
  code(O("criterio"), `const f = $('${O("formulario")}').first().json;
const runs = $('${O("opciones")}').first().json.runs;
const chosen = String(f['Ejecución (id — etapa estado — fichero)'] || '');
const picked = runs.find((r) => chosen && chosen.startsWith(r.id + ' — '));
if (!picked) throw new Error('Elige una ejecución de la lista');
return [{ json: { run_id: picked.id } }];`, [observeX + 880, 0]),
  http(O("run"), `=${BASE}/runs/{{ $('${O("criterio")}').item.json.run_id }}`, [observeX + 1100, 0],
    { onError: "continueRegularOutput" }),
  // The tail, not the whole log: a live battery writes megabytes. An offset inside a character
  // is a 400 from benchapi, so the node continues and the page prints the reason.
  http(O("log"), `=${BASE}/runs/{{ $('${O("criterio")}').item.json.run_id }}/log?offset={{ ($('${O("run")}').first().json.log_bytes || 0) > 65536 ? $('${O("run")}').first().json.log_bytes - 65536 : 0 }}`,
    [observeX + 1320, 0], { onError: "continueRegularOutput" }),
  code(O("página"), `${CHROME}
const run = $('${O("run")}').first().json;
if (run.error) {
  return [{ json: { html: STYLE + '<div class="wrap"><h2>No se pudo leer la ejecución</h2><pre>'
    + esc(run.error.message || JSON.stringify(run.error)) + '</pre></div>' } }];
}
// The current API names the GGUF in the script's sidecar (tables.model), not on the run: the
// battery writes it, so the page can say what was measured without any .nix.
const model = (run.tables && run.tables.model) || '';
const logJson = $input.first().json;
const text = logJson.text || (logJson.error ? 'Log no legible: ' + (logJson.error.message || JSON.stringify(logJson.error)) : '');
const tail = text.length > 20000 ? text.slice(-20000) : text;
const result = run.result ? JSON.stringify(run.result, null, 2) : '';
const open = run.state === 'queued' || run.state === 'running';
const html = STYLE + '<div class="wrap"><h2>' + esc(run.stage) + ' ' + chip(run.state) + '</h2>'
  + '<p class="sub">' + esc(model ? String(model).split('/').pop() : 'GGUF aún sin nombre: el sidecar lo escribe al terminar') + '</p>'
  + meta([['Modelo', '<code>' + esc(model || '(sin nombre todavía)') + '</code>'], ['Run', '<code>' + esc(run.id) + '</code>'],
          ['Creado', esc(run.created)], ['Duración', esc(run.duration_s) + ' s']])
  + '<h3>Veredicto</h3>' + card(run.stage, '<pre>' + esc(run.verdict || run.error || (open ? 'en curso' : '(sin veredicto)')) + '</pre>')
  + (result ? '<h3>Resultado</h3>' + card('result', '<pre>' + esc(result) + '</pre>') : '')
  + '<h3>Log</h3><p class="sub">cola de ' + text.length + ' bytes</p><details open><pre>' + esc(tail) + '</pre></details></div>';
return [{ json: { html } }];`, [observeX + 1540, 0]),
  formEnd(O("fin"), "Estado de la ejecución", `$('${O("página")}').first().json.html`, [observeX + 1760, 0]),
];

nodes.push(...observeNodes);
Object.assign(connections, {
  [O("inicio")]: { main: [[{ node: O("runs"), type: "main", index: 0 }]] },
  [O("runs")]: { main: [[{ node: O("opciones"), type: "main", index: 0 }]] },
  [O("opciones")]: { main: [[{ node: O("formulario"), type: "main", index: 0 }]] },
  [O("formulario")]: { main: [[{ node: O("criterio"), type: "main", index: 0 }]] },
  [O("criterio")]: { main: [[{ node: O("run"), type: "main", index: 0 }]] },
  [O("run")]: { main: [[{ node: O("log"), type: "main", index: 0 }]] },
  [O("log")]: { main: [[{ node: O("página"), type: "main", index: 0 }]] },
  [O("página")]: { main: [[{ node: O("fin"), type: "main", index: 0 }]] },
});

// ---------------------------------------------------------------------------- report

const reportX = 13600;
const R = (s) => `Report · ${s}`;
const reportNodes = [
  sticky("Report · nota", [
    "LA PÁGINA que se comparte: se elige un modelo y se lee todo lo medido.",
    "",
    "Se busca por el FICHERO, no por el id: cada fila guarda el GGUF que midió, así que un",
    "bench de un GGUF que aún no tiene .nix se lee escribiendo su ruta en el segundo campo.",
    "",
    "El registro es una tabla de n8n (bench_runs), no Postgres todavía: se migra sin tocar el resto.",
    "Los logs no se copian: viven en el LXC, en /var/lib/benchapi/runs/<run_id>, y la tabla guarda el id.",
    "",
    "La 'receta' es el último veredicto de cada etapa, tal cual lo imprimió el instrumento.",
    "No se deduce ni se redondea: la decisión de qué se despliega sigue siendo de una persona.",
    "",
    "Una ejecución que nunca llegó a la tabla (workflow perdido) se lee en 'Estado', por su id.",
  ].join("\n"), [reportX, -420], 980, 420),
  formTrigger(R("inicio"), "Informe · paso 1 de 2",
    "<p>Pulsa <b>Continuar</b>: se consulta qué modelos sirve el host y la página siguiente los ofrece en un desplegable.</p>",
    [reportX, 0]),
  http(R("catalogo"), `${BASE}/models`, [reportX + 220, 0], { onError: "continueRegularOutput" }),
  code(R("opciones"), OPTIONS_CODE(`(models) => [
    { fieldLabel: 'Modelo (.nix)', fieldType: 'dropdown', requiredField: false,
      fieldOptions: { values: ${MODEL_OPTIONS} } },
    { fieldLabel: 'GGUF (ruta)', requiredField: false, placeholder: 'p. ej. /models/<carpeta>/<fichero>.gguf si aún no tiene .nix' },
  ];`), [reportX + 440, 0]),
  formPage(R("formulario"), "Informe · paso 2 de 2", [reportX + 660, 0]),
  // The criterion is always the file: every row carries the GGUF it measured, whether or not the
  // file had an id when it ran. A picked model supplies its path; a typed path wins.
  code(R("criterio"), `const f = $json;
const models = $('${R("opciones")}').first().json.models;
const chosen = String(f['Modelo (.nix)'] || '');
const picked = models.find((m) => chosen && chosen.startsWith(m.id + ' — '));
const typed = String(f['GGUF (ruta)'] || '').trim();
const gguf = typed ? (typed.startsWith('/') ? typed : '/models/' + typed) : (picked ? picked.path : '');
if (!gguf) throw new Error('Elige un modelo de la lista o escribe la ruta de un GGUF');
if (!/\\.gguf$/i.test(gguf)) throw new Error('La ruta debe nombrar el fichero .gguf, no solo la carpeta: ' + gguf);
return [{ json: { gguf, label: picked ? chosen : gguf } }];`, [reportX + 880, 0]),
  {
    parameters: {
      resource: "row", operation: "get",
      dataTableId: tableLocator,
      matchType: "anyCondition",
      filters: { conditions: [{ keyName: "gguf", condition: "eq", keyValue: "={{ $json.gguf }}" }] },
      returnAll: true,
      orderBy: true, orderByColumn: "created", orderByDirection: "DESC",
    },
    id: id(), name: R("filas"), type: "n8n-nodes-base.dataTable", typeVersion: 1.1, position: [reportX + 1100, 0],
    // An empty table returns zero items, and a branch with zero items never reaches the Form
    // Ending: the browser falls back to n8n's own completion screen. One empty item keeps the
    // page, which then says there are no measurements.
    alwaysOutputData: true,
    onError: "continueRegularOutput",
  },
  code(R("página"), `${CHROME}
const rows = $input.all().map((i) => i.json).filter((r) => r && r.run_id);
const model = $('${R("criterio")}').first().json.label;
if (!rows.length) {
  return [{ json: { html: STYLE + '<div class="wrap"><h2>' + esc(model) + '</h2>'
    + '<p class="miss">No hay medidas guardadas para ese GGUF.</p>'
    + '<p class="foot">Una ejecución que nunca llegó a la tabla se lee en <b>Estado</b>, por su id.</p></div>' } }];
}
// The form-end exists to hand back the .nix: a paste-ready flag block, then the evidence behind it.
// The instrument names its own winner in spec and ctx; the battery names none, so the preset takes
// its fastest fixed -b/-ub row (sweeps are skipped: the cell they report has no name) and keeps that
// row's own -ctk/-ctv — never a value it was not measured with.
const latest = {};
for (const r of rows) { if (!latest[r.stage]) { latest[r.stage] = r; } }
const parse = (s) => { try { return s ? JSON.parse(s) : null; } catch (e) { return null; } };
const argOf = (args, name) => {
  const toks = String(args || '').split(' ');
  const i = toks.indexOf(name);
  return i >= 0 ? toks[i + 1] : null;
};
const tableOf = (stage) => (latest[stage] ? parse(latest[stage].tables) : null);

const tb = tableOf('battery');
const measured = tb && Array.isArray(tb.rows) ? tb.rows.filter((x) => typeof x.tg64 === 'number') : [];
const fixed = measured.filter((x) => {
  const b = argOf(x.args, '-b'), ub = argOf(x.args, '-ub');
  return b && ub && b.indexOf(',') < 0 && ub.indexOf(',') < 0;
});
const bySpeed = (list) => list.slice().sort((a, b) => (b.tg64 - a.tg64) || ((b.pp || 0) - (a.pp || 0)))[0];
const pool = fixed.length ? fixed : measured;
const bestTg = bySpeed(pool) || null;
// A candidate has to stay within 3 % of the fastest: the winner rule is not "whatever is cheapest",
// it is a speed class, and a 20 % slower row is not an option however little memory it uses.
const nearRows = bestTg ? pool.filter((row) => row.tg64 >= 0.97 * bestTg.tg64) : [];
const bestPp = nearRows.slice().sort((a, b) => ((b.pp || 0) - (a.pp || 0)) || (b.tg64 - a.tg64))[0] || null;
const withVram = nearRows.filter((row) => typeof row.vram === 'number');
const bestVram = withVram.slice().sort((a, b) => (a.vram - b.vram) || (b.tg64 - a.tg64))[0] || null;

const specRes = latest['spec-grid'] ? (parse(latest['spec-grid'].result) || {}) : {};
const specWin = specRes.winner && !/^none/.test(specRes.winner) ? specRes.winner : null;
const specRows = (tableOf('spec-grid') || {}).rows || [];
const specRow = specWin ? specRows.find((x) => x.arm === specWin) : null;

const ceilTables = tableOf('ceiling') || {};
const ctxWins = Array.isArray(ceilTables.arm_results)
  ? ceilTables.arm_results.filter((a) => a.winner === 'ctx' && a.ctx) : [];
const ladderTables = tableOf('ladder') || {};
const depths = Array.isArray(ladderTables.rungs)
  ? ladderTables.rungs.map((x) => x.depth).filter((d) => typeof d === 'number') : [];

// The shared tail of every preset: the spec winner and the window are the same whichever battery
// row wins, because both were measured on top of this file.
const shared = [];
if (specWin) {
  shared.push({
    flags: (specRow && specRow.spec_flags) || specWin,
    note: 'spec · ganador ' + specWin + (specRow && specRow.temp != null && specRow.temp !== '' ? ' · TEMP ' + specRow.temp : ''),
  });
}
ctxWins.forEach((a) => shared.push({
  flags: '--ctx-size ' + a.ctx,
  note: 'ctx · ' + (a.arm ? a.arm + ' · ' : '') + (a.hwm != null ? 'VmHWM ' + a.hwm + ' MiB' : '') + (a.margin != null ? ' · margen ' + a.margin + ' MiB' : ''),
}));

const benchFlags = (row) => ['-b', '-ub', '-ctk', '-ctv']
  .map((name) => { const v = argOf(row.args, name); return v ? name + ' ' + v : ''; })
  .filter(Boolean).join(' ');

// Three offers, one per objective the loop trades between. The same row can win two of them; it is
// printed once with both labels instead of repeating the block.
const offers = [];
const offer = (label, row, note) => {
  if (!row) { return; }
  const seen = offers.find((o) => o.row.args === row.args);
  if (seen) { seen.label += ' · ' + label; if (!seen.note2) { seen.note2 = note; } return; }
  offers.push({ label, row, note });
};
if (bestTg) { offer('más rápido', bestTg, 'tg64 ' + bestTg.tg64 + ' · pp ' + bestTg.pp + (bestTg.vram != null ? ' · ' + bestTg.vram + ' MiB' : '')); }
if (bestPp) { offer('mejor prefill', bestPp, 'pp ' + bestPp.pp + ' · tg64 ' + bestPp.tg64 + (bestPp.vram != null ? ' · ' + bestPp.vram + ' MiB' : '')); }
if (bestVram) { offer('menos VRAM', bestVram, 'vram ' + bestVram.vram + ' MiB · tg64 ' + bestVram.tg64 + ' · pp ' + bestVram.pp); }

const presetCard = (o, n) => {
  const lines = [benchFlags(o.row)].concat(shared.map((s) => s.flags + '   # ' + s.note));
  return card('Preset ' + n + ' · ' + o.label,
    '<pre>' + esc(lines.join('\\n')) + '</pre>'
    + '<p class="sub">battery · ' + esc(o.note) + '</p>'
    + '<p class="foot">' + esc(o.row.args) + '</p>');
};
const presets = offers.map((o, i) => presetCard(o, i + 1)).join('');
const presetCards = presets || card('Preset para el .nix', '<p class="miss">faltan medidas: sin batería, grid y techo no hay preset</p>');

let benchBody = '<p class="miss">no medido</p>';
if (latest.battery) {
  benchBody = bestTg
    ? '<pre>' + esc(bestTg.args) + '</pre><p class="sub">máx tg64 ' + esc(bestTg.tg64) + ' · pp ' + esc(bestTg.pp)
      + ' — la mejor de ' + measured.length + ' filas medidas</p>'
    : '<pre>' + esc(latest.battery.verdict) + '</pre><p class="miss">sin tablas: fila medida antes del sidecar</p>';
}

let specBody = '<p class="miss">no medido</p>';
if (latest['spec-grid']) {
  specBody = specWin
    ? '<pre>' + esc((specRow && specRow.spec_flags) || specWin) + '</pre><p class="sub">ganador ' + esc(specWin)
      + esc(specRow && specRow.temp != null && specRow.temp !== '' ? ' · TEMP ' + specRow.temp : '') + '</p>'
    : '<pre>' + esc(latest['spec-grid'].verdict) + '</pre><p class="miss">ningún candidato ganó</p>';
} else if (latest.probe) {
  specBody = '<pre>' + esc(latest.probe.verdict) + '</pre><p class="miss">solo probe: reserva de memoria, sin flags</p>';
}

let ctxBody = '<p class="miss">no medido</p>';
if (latest.ceiling) {
  ctxBody = ctxWins.length
    ? '<pre>' + ctxWins.map((a) => '--ctx-size ' + a.ctx + (a.arm ? '   # ' + a.arm : '')).join('\\n') + '</pre>'
    : '<pre>' + esc(latest.ceiling.verdict) + '</pre>';
  if (latest.ladder) {
    ctxBody += '<p class="sub">ladder · ' + esc(latest.ladder.verdict)
      + (depths.length ? ' · profundidad máxima ' + esc(Math.max.apply(null, depths)) : '') + '</p>';
  }
}

const recipe = '<div class="grid">'
  + presetCards
  + card('Bench · flags', benchBody)
  + card('Spec · flags', specBody)
  + card('Ctx · ventana', ctxBody)
  + '</div>'
  + '<p class="foot">Cada preset trae las flags de una fila medida, más el ganador de spec y la '
  + 'ventana del techo. Las filas de la batería se midieron con <code>-t 1</code>: si el servidor '
  + 'sirve con 8 hilos, repite la batería con <code>threads=8</code> antes de citar el par '
  + '<code>-b/-ub</code>. La VRAM es el pico que la propia tabla del brazo imprimió, no la del techo.</p>';
const table = rows.map((r) => '<tr><td>' + esc(r.created) + '</td><td>' + esc(r.stage) + '</td><td>' + chip(r.state)
  + '</td><td>' + esc(r.verdict) + '</td><td>' + esc(r.duration_s) + ' s</td><td><code>' + esc(r.run_id) + '</code></td></tr>').join('');
return [{ json: { html:
  STYLE + '<div class="wrap"><h2>' + esc(model) + '</h2>'
  + '<p class="sub">' + rows.length + ' ejecución(es) · ' + Object.keys(latest).length + ' etapa(s) medida(s)</p>'
  + '<h3>Presets para el .nix (tres objetivos, lo mejor medido de cada etapa)</h3>' + recipe
  + rows.filter(r => r.stage === 'ladder').map(r => ladderEvidence(r.state, parse(r.tables), r.run_id, parse(r.knobs))).join('')
  + '<h3>Ejecuciones</h3><table>'
  + '<tr><th>Fecha</th><th>Etapa</th><th>Estado</th><th>Veredicto</th><th>Duración</th><th>Run</th></tr>'
  + table + '</table>'
  + '<p class="foot">Los logs están en el host: <code>/var/lib/benchapi/runs/&lt;run_id&gt;/log.txt</code>. '
  + 'Un GGUF sin <code>.nix</code> se busca por su ruta.</p></div>' } }];`, [reportX + 1320, 0]),
  formEnd(R("fin"), "Informe del modelo", `$('${R("página")}').first().json.html`, [reportX + 1540, 0]),
];

nodes.push(...reportNodes);
Object.assign(connections, {
  [R("inicio")]: { main: [[{ node: R("catalogo"), type: "main", index: 0 }]] },
  [R("catalogo")]: { main: [[{ node: R("opciones"), type: "main", index: 0 }]] },
  [R("opciones")]: { main: [[{ node: R("formulario"), type: "main", index: 0 }]] },
  [R("formulario")]: { main: [[{ node: R("criterio"), type: "main", index: 0 }]] },
  [R("criterio")]: { main: [[{ node: R("filas"), type: "main", index: 0 }]] },
  [R("filas")]: { main: [[{ node: R("página"), type: "main", index: 0 }]] },
  [R("página")]: { main: [[{ node: R("fin"), type: "main", index: 0 }]] },
});

// ---------------------------------------------------------------------------- emit

const workflow = {
  id: "FqUHrs9xouzxrTtf",
  name: "LLM bench · benchapi (bench, spec, ctx, prueba suelta, estado, informe)",
  nodes,
  connections,
  settings: { executionOrder: "v1", binaryMode: "separate" },
  active: false,
};

fs.writeFileSync(path.join(out, "benchapi.json"), JSON.stringify(workflow, null, 2));

// The generator refuses to write a workflow n8n would load with a dangling connection.
const names = new Set(nodes.map((n) => n.name));
const broken = [];
for (const [src, conn] of Object.entries(connections)) {
  if (!names.has(src)) broken.push(`source ${src}`);
  for (const branch of conn.main) for (const c of branch) if (!names.has(c.node)) broken.push(`${src} -> ${c.node}`);
}
if (broken.length) {
  console.error(`benchapi.json: BROKEN ${broken.join(", ")}`);
  process.exit(1);
}
const stickies = nodes.filter((n) => n.type.endsWith("stickyNote")).length;
console.log(`benchapi.json: ${nodes.length} nodes (${stickies} stickies), connections ok`);
