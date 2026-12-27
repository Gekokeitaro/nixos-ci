// Local harness: runs the workflow's Code nodes with fake $ / $input, the closest check to n8n
// that does not need n8n. Not committed.
// The JSON comes from N8N_DIR when set (the build's artifact dir), else from beside this file.
const path = require("path");
const w = require(path.join(process.env.N8N_DIR || __dirname, "benchapi.json"));

const node = (name) => w.nodes.find((n) => n.name === name).parameters.jsCode;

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

const models = [{ id: "Model A", path: "/models/a/A-Q4.gguf" }, { id: "Model B", path: "/models/b/B-Q6.gguf" }, { id: "Proxy", path: "" }];

function updatesOffset(page, params) {
  return page.paginationMode === "updateAParameterInEachRequest" &&
    params.length === 1 && params[0].type === "qs" && params[0].name === "offset";
}

// HTTP Request 4.5 hides completeExpression unless "Other" is selected.
const pageExpr = (expr) => new Function("$pageCount", "$response", `return (${expr.match(/^=\{\{(.+)\}\}$/)[1]});`);
for (const prefix of ["Bench", "Spec", "Ctx", "One"]) {
  const log = w.nodes.find((n) => n.name === `${prefix} · log`);
  const page = log.parameters.options.pagination.pagination;
  const params = page.parameters.parameters;
  ok(`${prefix} enables the completion expression`, page.paginationCompleteWhen === "other");
  ok(`${prefix} updates the offset query parameter`, updatesOffset(page, params));
  const offset = pageExpr(params[0].value);
  const done = pageExpr(page.completeExpression);
  ok(`${prefix} starts at zero`, offset(0, { body: {} }) === 0);
  const first = { body: { next: 317, eof: false } };
  ok(`${prefix} follows the cursor until EOF`, done(1, first) === false && offset(1, first) === 317 &&
    done(2, { body: { eof: true } }) === true);
  ok(`${prefix} rejects non-boolean EOF`, [undefined, "true"].every((eof) => done(1, { body: { eof } }) === false));
}

// 1. The dropdown is built, and a dead catalog still renders a form.
const fields = (out) => JSON.parse(out[0].json.fieldsJson);
const withCatalog = fields(run(node("Bench · opciones"), { input: [{ json: { models } }] }));
ok("bench fields with catalog", withCatalog.length === 5);
ok("dropdown shows the file name", withCatalog[0].fieldOptions.values.some((v) => v.option === "Model B — B-Q6.gguf"));
ok("dropdown hides a model with no file", !withCatalog[0].fieldOptions.values.some((v) => v.option.startsWith("Proxy")));
ok("bench fields without catalog", fields(run(node("Bench · opciones"), { input: [{ json: { error: "boom" } }] })).length === 4);

// 2. A picked id resolves to its path; a typed path wins; neither is an error.
const solicitud = node("Bench · solicitud");
const bench = (form) => run(solicitud, { input: [], nodes: { "Bench · formulario": form, "Bench · opciones": { models } } })[0].json;
const byId = bench({ "Modelo (.nix)": "Model B — B-Q6.gguf", device: "ROCm0", load_mode: "auto" });
ok("bench by id", byId.model === "/models/b/B-Q6.gguf", JSON.stringify(byId));
ok("bench knobs", byId.knobs.device === "ROCm0" && byId.knobs.load_mode === "auto");
const byPath = bench({ "GGUF (ruta)": "/models/c/C.gguf" });
ok("bench by typed path", byPath.model === "/models/c/C.gguf", JSON.stringify(byPath));
ok("bench no knobs", Object.keys(byPath.knobs).length === 0);
const bare = bench({ "GGUF (ruta)": "c/C.gguf" });
ok("bench completes a bare path", bare.model === "/models/c/C.gguf");
const withThreads = bench({ "GGUF (ruta)": "/models/c/C.gguf", threads: "8" });
ok("bench sends threads as a number", withThreads.knobs.threads === 8, JSON.stringify(withThreads.knobs));
let threadsRefused = false;
try { bench({ "GGUF (ruta)": "/models/c/C.gguf", threads: "ocho" }); } catch { threadsRefused = true; }
ok("bench refuses a non-integer threads", threadsRefused);
threadsRefused = false;
try { bench({ "GGUF (ruta)": "/models/c/C.gguf", threads: "0" }); } catch { threadsRefused = true; }
ok("bench refuses zero threads", threadsRefused);
let folderRefused = false;
try { bench({ "GGUF (ruta)": "/models/c/" }); } catch { folderRefused = true; }
ok("bench refuses a folder instead of a file", folderRefused);
let threw = false;
try { bench({}); } catch { threw = true; }
ok("bench refuses no model", threw);

// 3. Ctx decides ceiling vs ladder from the fields.
const ctx = (form) => run(node("Ctx · solicitud"), { input: [], nodes: { "Ctx · formulario": form, "Ctx · opciones": { models } } })[0].json;
const ceiling = ctx({ "Modelo (.nix)": "Model A — A-Q4.gguf", ceiling: "65536" });
ok("ctx defaults to ceiling 64k", ceiling.stage === "ceiling" && ceiling.knobs.ceiling === 65536, JSON.stringify(ceiling));
const ladder = ctx({ "Modelo (.nix)": "Model A — A-Q4.gguf", depths: "8192 16384, 32768" });
ok("ctx ladder depths", ladder.stage === "ladder" && ladder.knobs.depths.join(",") === "8192,16384,32768", JSON.stringify(ladder.knobs));

// 3b. Spec: the grid is the default, phases reach argv, and the exclusive pairs are refused.
const spec = (form) => run(node("Spec · solicitud"), { input: [], nodes: { "Spec · formulario": form, "Spec · opciones": { models } } })[0].json;
ok("spec grid is the default", spec({ "GGUF (ruta)": "/models/c/C.gguf" }).stage === "spec-grid");
const withPhases = spec({ "GGUF (ruta)": "/models/c/C.gguf", phases: "types nmax" });
ok("spec sends the phases as a list", withPhases.stage === "spec-grid" && withPhases.knobs.phase.join(",") === "types,nmax", JSON.stringify(withPhases));
ok("spec refine keeps the axis", spec({ "GGUF (ruta)": "/models/c/C.gguf", "refine axis": "temp" }).knobs.axis === "temp");
ok("spec probe sends arms", spec({ "GGUF (ruta)": "/models/c/C.gguf", "probe arms": "none mtp" }).stage === "probe");
const probe = spec({ "GGUF (ruta)": "/models/c/C.gguf", "probe arms": ",none,\tmtp ngram," });
ok("spec probe splits arms on commas and whitespace", JSON.stringify(probe.knobs.arms) === '["none","mtp","ngram"]');
for (const [form, message] of [
  [{ "probe arms": "none", "refine axis": "temp" }, "Choose probe arms or a refine axis, not both"],
  [{ "probe arms": ", ,\t," }, "Supply at least one probe arm"],
]) {
  let error;
  try { spec({ "GGUF (ruta)": "/models/c/C.gguf", ...form }); } catch (e) { error = e.message; }
  ok(`spec rejects invalid probe: ${message}`, error === message);
}
let specRefused = false;
try { spec({ "GGUF (ruta)": "/models/c/C.gguf", "probe arms": "none", phases: "ngram" }); } catch { specRefused = true; }
ok("spec refuses probe arms with phases", specRefused);
specRefused = false;
try { spec({ "GGUF (ruta)": "/models/c/C.gguf", "refine axis": "temp", phases: "ngram" }); } catch { specRefused = true; }
ok("spec refuses an axis with phases", specRefused);

// 4. A one-off stage keeps its knobs, and a broken JSON says so.
const one = (form) => run(node("One · solicitud"), { input: [], nodes: { "One · formulario": form, "One · opciones": { models } } })[0].json;
ok("one keeps knobs", one({ "Modelo (.nix)": "Model A — A-Q4.gguf", stage: "ladder", "knobs (JSON)": '{"depths":[8192]}' }).knobs.depths[0] === 8192);
ok("one can ask for mtp-head", one({ "Modelo (.nix)": "Model A — A-Q4.gguf", stage: "mtp-head" }).stage === "mtp-head");
threw = false;
try { one({ "Modelo (.nix)": "Model A — A-Q4.gguf", stage: "ladder", "knobs (JSON)": "{depths}" }); } catch { threw = true; }
ok("one refuses broken knobs", threw);

// 5. The row and the page.
const runJson = {
  id: "20261210T101010Z-abcdef", stage: "battery", state: "done", created: "2026-12-10T10:10:10Z",
  duration_s: 812, verdict: "saved tg64=17.2 pp=88.4 (base tg64=16.9 pp=87.1)", result: { tg64: 17.2, pp: 88.4 },
  tables: { model: "/models/b/B-Q6.gguf" },
};
const row = run(node("Bench · fila"), {
  input: [{ json: { text: "line one\n" } }, { json: { text: "saved tg64=17.2\n" } }],
  nodes: {
    "Bench · estado": runJson,
    "Bench · solicitud": byId,
    "Bench · opciones": { models },
  },
})[0].json;
ok("row id and stage", row.run_id === runJson.id && row.stage === "battery");
ok("row model id from path", row.model_id === "Model B", row.model_id);
ok("row preserves API data in the CSV column types", row.duration_s === 812 && row.created === runJson.created &&
  JSON.parse(row.tables).model === byId.model && JSON.parse(row.result).tg64 === 17.2 &&
  row.knobs === JSON.stringify(byId.knobs));
const failedRow = run(node("Bench · fila"), {
  input: [{ json: { text: "failed" } }],
  nodes: {
    "Bench · estado": { ...runJson, state: "failed", verdict: null, error: "failed", result: null, tables: null, duration_s: 0 },
    "Bench · solicitud": byId,
    "Bench · opciones": { models },
  },
})[0].json;
ok("failure keeps error and zero duration without inventing results", failedRow.verdict === "failed" &&
  failedRow.duration_s === 0 && failedRow.result === "" && failedRow.tables === "");
ok("row keeps the log tail", row.html.includes("saved tg64=17.2"));
ok("row has no log column", !("log" in row));
ok("row page carries the styles and the state chip", row.html.includes("<style>") && row.html.includes('class="chip done"'));

// 6. The report: the criterion is the file, so a GGUF with no .nix is readable.
const criterio = (form) => run(node("Report · criterio"), {
  input: [{ json: form }], nodes: { "Report · opciones": { models } },
})[0].json;
const byModel = criterio({ "Modelo (.nix)": "Model B — B-Q6.gguf" });
ok("report resolves the picked model to its file", byModel.gguf === "/models/b/B-Q6.gguf" && byModel.label.startsWith("Model B"), JSON.stringify(byModel));
const byTyped = criterio({ "GGUF (ruta)": "/models/new/N.gguf" });
ok("report accepts a GGUF with no .nix", byTyped.gguf === "/models/new/N.gguf" && !byTyped.label.startsWith("Model"), JSON.stringify(byTyped));
ok("report completes a bare path", criterio({ "GGUF (ruta)": "new/N.gguf" }).gguf === "/models/new/N.gguf");
ok("report prefers the typed path over the dropdown", criterio({ "Modelo (.nix)": "Model B — B-Q6.gguf", "GGUF (ruta)": "/models/new/N.gguf" }).gguf === "/models/new/N.gguf");
folderRefused = false;
try { criterio({ "GGUF (ruta)": "/models/new/" }); } catch { folderRefused = true; }
ok("report refuses a folder instead of a file", folderRefused);
threw = false;
try { criterio({}); } catch { threw = true; }
ok("report refuses neither model nor path", threw);

const page = run(node("Report · página"), {
  input: [
    { json: { created: "2026-12-10T10:10:10Z", stage: "battery", state: "done", verdict: "saved tg64=17.2", duration_s: 812, run_id: "r1", model_id: "Model B", gguf: "/models/b/B.gguf", result: "{}", knobs: "{}" } },
    { json: { created: "2026-12-09T10:10:10Z", stage: "ceiling", state: "done", verdict: "ceiling: 65536 tokens", duration_s: 90, run_id: "r2", model_id: "Model B", gguf: "/models/b/B.gguf", result: "{}", knobs: "{}" } },
  ],
  nodes: { "Report · criterio": { label: "Model B" } },
})[0].json;
ok("page names the model", page.html.includes("Model B"));
ok("page carries the recipe", page.html.includes("saved tg64=17.2") && page.html.includes("65536 tokens"));
ok("page lists both runs", page.html.includes("r1") && page.html.includes("r2"));
ok("page survives no rows", run(node("Report · página"), { input: [], nodes: { "Report · criterio": { label: "X" } } })[0].json.html.includes("No hay medidas"));

// 6b. The recipe is grouped by the three questions, and a group nobody measured says so.
const rowOf = (stage, created, verdict, run_id) => ({
  json: { created, stage, state: "done", verdict, duration_s: 60, run_id, model_id: "", gguf: "/models/b/B.gguf", result: "{}", knobs: "{}" },
});
const pageStyled = page.html.includes("<style>") && page.html.includes('class="chip done"');
ok("report page carries the styles and the state chip", pageStyled);
const onlyBench = run(node("Report · página"), {
  input: [rowOf("battery", "2026-12-10T10:00:00Z", "saved tg64=17.2", "r1")],
  nodes: { "Report · criterio": { label: "Model B" } },
})[0].json;
ok("recipe names the three groups", ["Bench · flags", "Spec · flags", "Ctx · ventana"].every((g) => onlyBench.html.includes(g)));
ok("an unmeasured spec and ctx say no medido", (onlyBench.html.match(/no medido/g) || []).length === 2);

// 6c. The recipe is the configuration, not the verdict: the flags the sidecar measured.
const withTables = (row, tables) => ({ json: Object.assign({}, row.json, { tables: JSON.stringify(tables) }) });
const flagsRow = { json: Object.assign({}, rowOf("spec-grid", "2026-12-10T12:00:00Z", "winner    mtp_nmax2 pooled 1.043", "r3").json, { result: JSON.stringify({ winner: "mtp_nmax2_nmin1_pmin0" }) }) };
const flagsPage2 = run(node("Report · página"), {
  input: [
    withTables(rowOf("battery", "2026-12-10T10:00:00Z", "saved tg64=17.2", "r1"), {
      rows: [
        { args: "-p 512,4096 -ctk f16,q8_0 -ctv f16,q8_0 -b 256,2048 -ub 128,512", tg64: 20.0, pp: 99.0, vram: 16000 },
        { args: "-ctk f16 -ctv f16 -b 4096 -ub 4096", tg64: 17.2, pp: 88.4, vram: 14669 },
        { args: "-ctk f16 -ctv f16 -b 256 -ub 128", tg64: 17.0, pp: 95.0, vram: 13000 },
        { args: "-ctk f16 -ctv f16 -b 4096 -ub 1024", tg64: 17.1, pp: 90.0, vram: 12000 },
        { args: "-ctk f16 -ctv f16 -b 2048 -ub 2048", tg64: 10.0, pp: 70.0, vram: 5000 },
      ],
    }),
    withTables(flagsRow, {
      rows: [{ arm: "mtp_nmax2_nmin1_pmin0", spec_flags: "--spec-type draft-mtp --spec-draft-n-max 2 --spec-draft-p-min 0", temp: 0.8 }],
    }),
    withTables(rowOf("ceiling", "2026-12-10T13:00:00Z", "ceiling: 65536 tokens", "r4"), {
      arm_results: [{ arm: "mtp", winner: "ctx", ctx: 65536, hwm: 11237, margin: 2048 }],
    }),
    withTables(rowOf("ladder", "2026-12-10T14:00:00Z", "arm=mtp depth=32768 total=32768", "r5"), {
      rungs: [{ depth: 32768 }, { depth: 65536 }],
    }),
  ],
  nodes: { "Report · criterio": { label: "Model B" } },
})[0].json;
ok("three presets, one per objective", ["Preset 1 · más rápido", "Preset 2 · mejor prefill", "Preset 3 · menos VRAM"].every((t) => flagsPage2.html.includes(t)));
ok("the fast preset is the fastest fixed row", flagsPage2.html.includes("-b 4096 -ub 4096 -ctk f16 -ctv f16"));
ok("the prefill preset is the best pp inside the speed class", flagsPage2.html.includes("-b 256 -ub 128 -ctk f16 -ctv f16"));
ok("the vram preset is the lightest inside the speed class", flagsPage2.html.includes("-b 4096 -ub 1024 -ctk f16 -ctv f16"));
ok("a row below 97 % of the fastest is not offered", !/Preset \\d · [^<]*2048 -ub 2048/.test(flagsPage2.html));
ok("every preset carries the spec flags", (flagsPage2.html.match(/--spec-draft-n-max 2/g) || []).length >= 3);
ok("every preset carries the ctx-size", (flagsPage2.html.match(/--ctx-size 65536/g) || []).length >= 3);
ok("preset comments name the source and the numbers", flagsPage2.html.includes("vram 12000 MiB") && flagsPage2.html.includes("VmHWM 11237 MiB"));
ok("preset warns that the battery was read at one thread", flagsPage2.html.includes("8 hilos"));
ok("bench recipe prints the rule and the row count", flagsPage2.html.includes("máx tg64 17.2") && flagsPage2.html.includes("la mejor de 5 filas medidas"));
ok("spec recipe is the winner's spec flags", flagsPage2.html.includes("--spec-type draft-mtp --spec-draft-n-max 2 --spec-draft-p-min 0"));
ok("spec recipe names the winner and its TEMP", flagsPage2.html.includes("ganador mtp_nmax2_nmin1_pmin0") && flagsPage2.html.includes("TEMP 0.8"));
ok("ctx recipe is the measured ctx-size", flagsPage2.html.includes("--ctx-size 65536") && flagsPage2.html.includes("# mtp"));
ok("ctx recipe quotes the ladder depth", flagsPage2.html.includes("profundidad máxima 65536"));

// 6d. One row can win two objectives: it is printed once, with both labels.
const sameRow = run(node("Report · página"), {
  input: [
    withTables(rowOf("battery", "2026-12-10T10:00:00Z", "saved tg64=17.2", "r1"), {
      rows: [{ args: "-ctk f16 -ctv f16 -b 4096 -ub 4096", tg64: 17.2, pp: 88.4, vram: 14669 }],
    }),
  ],
  nodes: { "Report · criterio": { label: "Model B" } },
})[0].json;
ok("one row winning twice is one preset with both labels", (sameRow.html.match(/Preset 1 ·/g) || []).length === 1 && sameRow.html.includes("más rápido · mejor prefill · menos VRAM"));


const fallback = run(node("Report · página"), {
  input: [rowOf("battery", "2026-12-10T10:00:00Z", "saved tg64=17.2 pp=88.4", "r1")],
  nodes: { "Report · criterio": { label: "Model B" } },
})[0].json;
ok("a row without tables falls back to its verdict", fallback.html.includes("saved tg64=17.2") && fallback.html.includes("antes del sidecar"));

// 7. Observe: a run someone else started, read from the store and nothing else.
const runs = [
  { id: "20261209T235221Z-92f4fd", stage: "battery", state: "running", created: "2026-12-09T23:52:21Z" },
  { id: "20261209T100000Z-000001", stage: "ceiling", state: "done", created: "2026-12-09T10:00:00Z" },
];
const estadoOpciones = run(node("Estado · opciones"), { input: [{ json: { runs } }] })[0].json;
const estadoFields = JSON.parse(estadoOpciones.fieldsJson);
ok("observe lists the runs newest first", estadoFields[0].fieldOptions.values[0].option.startsWith(runs[1].id), JSON.stringify(estadoFields[0].fieldOptions.values));
ok("observe names the state", estadoFields[0].fieldOptions.values.some((v) => v.option.includes("battery running")));
threw = false;
try { run(node("Estado · opciones"), { input: [{ json: { runs: [] } }] }); } catch { threw = true; }
ok("observe says so when the store is empty", threw);

const estadoCriterio = run(node("Estado · criterio"), {
  input: [{ json: { "Ejecución (id — etapa estado — fichero)": runs[0].id + " — battery running" } }],
  nodes: {
    "Estado · formulario": { "Ejecución (id — etapa estado — fichero)": runs[0].id + " — battery running" },
    "Estado · opciones": { runs },
  },
})[0].json;
ok("observe parses the run id back", estadoCriterio.run_id === runs[0].id, JSON.stringify(estadoCriterio));

const estadoPage = run(node("Estado · página"), {
  input: [{ json: { text: "reference tg64=5.65 pp=38.43\n", next: 30, eof: false } }],
  nodes: {
    "Estado · run": {
      id: runs[0].id, stage: "battery", state: "running", created: runs[0].created,
      duration_s: null, verdict: null, result: null, tables: { model: "/models/byteshape-qwen3.8-27b/N.gguf" },
    },
  },
})[0].json;
ok("observe names the GGUF the run measures", estadoPage.html.includes("/models/byteshape-qwen3.8-27b/N.gguf"), estadoPage.html.slice(0, 120));
ok("observe shows the live log tail", estadoPage.html.includes("reference tg64=5.65"));
ok("observe says a run is still in progress", estadoPage.html.includes("en curso"));

if (fail) { console.error(`${fail} check(s) failed`); process.exit(1); }
console.log("all code-node checks pass");
