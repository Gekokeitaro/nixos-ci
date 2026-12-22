// Node constructors every n8n workflow generator in n8n/ shares: the form-first page shape, the
// HTTP call carrying the instance's Header Auth credential, and the chrome of a completion page.
//
// Usage:
//   const nodes = require("../lib/workflow-nodes");
//   const { id, formTrigger, http, ... } = nodes.forWorkflow({ prefix, cred, formDescription });
//
// `id` counts from 1 per generator run, so a node id stays stable as long as the nodes are built in
// the same order — which is why every generator keeps its own sequence through this module.

// One visual language for every completion page. n8n renders the response as HTML, so the style
// travels in the page; it is a literal because a Code node has no templating engine to import with.
// Colours are the UI's own greys with alpha, so the page reads in light and dark without a theme.
const CSS = `.wrap{font:14px/1.55 system-ui,-apple-system,"Segoe UI",sans-serif;max-width:1080px;padding:16px;
  color:#111827;background:#ffffff;border-radius:10px}
.wrap h2{font-size:20px;margin:0 0 2px;display:flex;align-items:center;gap:8px;color:#111827}
.wrap .sub{color:#6b7280;margin:0 0 16px}
.wrap h3{font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:#6b7280;margin:22px 0 8px}
.wrap dl{display:grid;grid-template-columns:max-content 1fr;gap:3px 14px;margin:0 0 8px}
.wrap dt{color:#6b7280}.wrap dd{margin:0;font-variant-numeric:tabular-nums;color:#111827}
.wrap .card{border:1px solid #e5e7eb;border-radius:10px;padding:12px 14px;background:#f9fafb;min-width:0}
.wrap .card h4{margin:0 0 6px;font-size:12px;text-transform:uppercase;letter-spacing:.05em;color:#6b7280}
.wrap .miss{color:#6b7280;font-style:italic;margin:0}
.wrap pre{margin:0;white-space:pre-wrap;word-break:break-word;color:#111827;
  font:12px/1.45 ui-monospace,SFMono-Regular,Consolas,monospace}
.wrap table{border-collapse:collapse;width:100%;font-size:13px;color:#111827}
.wrap th,.wrap td{text-align:left;padding:7px 9px;border-bottom:1px solid #e5e7eb;vertical-align:top}
.wrap th{font-size:11px;text-transform:uppercase;letter-spacing:.05em;color:#6b7280;font-weight:600}
.wrap code{font:12px ui-monospace,SFMono-Regular,Consolas,monospace;color:#111827}
.wrap details{margin-top:10px}
.wrap .chip{display:inline-block;border-radius:999px;padding:1px 9px;font-size:12px;font-weight:600;
  background:#e5e7eb;color:#111827}
.wrap .chip.done{background:#dcfce7;color:#14532d}.wrap .chip.failed{background:#fee2e2;color:#7f1d1d}
.wrap .chip.running{background:#fef3c7;color:#78350f}
.wrap .grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:10px}
.wrap .foot{color:#6b7280;font-size:12px;margin-top:18px}`;

// The right-aligned numeric column the ranking tables use; coreapi's page carries it, the bench's
// does not.
const CSS_NUM = "\n.wrap .num{text-align:right;font-variant-numeric:tabular-nums}";

// The esc/chip/card/meta helpers every page Code node begins with. n8n's response is HTML, so the
// page escapes its own data; `esc` is part of the code the node runs, not of this module.
const ESC = `const esc = (v) => String(v == null ? '' : v).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));`;

// The page preamble: the style literal plus the helpers above. `extra` appends workflow-specific
// rules — it lands inside the <style> the page carries.
function page(extra = "") {
  const STYLE = JSON.stringify(`<style>${CSS}${extra}</style>`);
  return `const STYLE = ${STYLE};
const chip = (s) => '<span class="chip ' + esc(s) + '">' + esc(s) + '</span>';
const card = (title, body) => '<div class="card"><h4>' + esc(title) + '</h4>' + body + '</div>';
const meta = (pairs) => '<dl>' + pairs.map(([k, v]) => '<dt>' + esc(k) + '</dt><dd>' + v + '</dd>').join('') + '</dl>';`;
}

// ctx carries what differs per generator: the id sequence, the Header Auth credential bound by id
// so an import needs no rebinding, and the line every form of that workflow shows.
function nodeId(prefix) {
  let seq = 0;
  return () => `${prefix}-${(++seq).toString().padStart(3, "0")}`;
}

function formTriggerNode(ctx, name, title, html, pos) {
  return {
    parameters: {
      formTitle: title,
      formDescription: ctx.formDescription,
      // No n8nUserAuth: on an HTTP instance its form auth runs the OAuth2 consent flow, and the
      // n8n-oauth-session cookie is Secure, so the browser drops it and the page answers
      // "Invalid or expired authorization session" (n8n issue #34955). The form URL is the
      // permission here; the API token still gates the run.
      formFields: { values: [{ fieldType: "html", html }] },
      options: { appendAttribution: false, buttonLabel: "Continuar" },
    },
    id: ctx.id(), name, type: "n8n-nodes-base.formTrigger", typeVersion: 2.6, position: pos, webhookId: ctx.id(),
  };
}

// A page in the middle of the flow: its fields are the JSON the previous Code node built, which is
// how a live list gets in. Must be reached from a Form Trigger, per the node's own contract.
function formPageNode(ctx, name, title, pos) {
  return {
    parameters: {
      operation: "page",
      defineForm: "json",
      jsonOutput: "={{ $json.fieldsJson }}",
      options: { formTitle: title, buttonLabel: "Lanzar" },
    },
    id: ctx.id(), name, type: "n8n-nodes-base.form", typeVersion: 2.5, position: pos,
  };
}

// The last page: arbitrary HTML, which is the only field type that may carry style and script.
// The expression is the node that built the page, not $json: the input there is the row a data
// table returned, and it carries no html.
function formEndNode(ctx, name, title, expr, pos) {
  return {
    parameters: {
      operation: "completion",
      respondWith: "showText",
      responseText: "={{ " + expr + " }}",
    },
    id: ctx.id(), name, type: "n8n-nodes-base.form", typeVersion: 2.5, position: pos,
  };
}

function httpNode(ctx, name, url, pos, opts = {}) {
  const { method = "GET", options = {}, body, auth = true, onError } = opts;
  const parameters = { method, url, options };
  if (body) {
    parameters.sendBody = true;
    parameters.specifyBody = "json";
    parameters.jsonBody = body;
  }
  const node = { parameters, id: ctx.id(), name, type: "n8n-nodes-base.httpRequest", typeVersion: 4.5, position: pos };
  if (auth) {
    parameters.authentication = "genericCredentialType";
    parameters.genericAuthType = "httpHeaderAuth";
    node.credentials = ctx.cred;
  }
  if (onError) node.onError = onError;
  return node;
}

const waitNode = (ctx, name, minutes, pos) => ({ parameters: { amount: minutes, unit: "minutes" }, id: ctx.id(), name, type: "n8n-nodes-base.wait", typeVersion: 1.1, position: pos, webhookId: ctx.id() });
const codeNode = (ctx, name, jsCode, pos) => ({ parameters: { jsCode }, id: ctx.id(), name, type: "n8n-nodes-base.code", typeVersion: 2, position: pos });
const stickyNode = (ctx, name, content, pos, width, height) => ({ parameters: { content, height, width, color: 5 }, id: ctx.id(), name, type: "n8n-nodes-base.stickyNote", typeVersion: 1, position: pos });

// The poll loop's exit: done, failed or cancelled ends the run.
const terminalNode = (ctx, name, pos) => ({
  parameters: {
    conditions: {
      options: { caseSensitive: true, leftValue: "", typeValidation: "strict", version: 3 },
      conditions: ["done", "failed", "cancelled"].map((s) => ({
        id: `c-${s}`, leftValue: "={{ $json.state }}", rightValue: s,
        operator: { type: "string", operation: "equals" },
      })),
      combinator: "or",
    },
    options: {},
  },
  id: ctx.id(), name, type: "n8n-nodes-base.if", typeVersion: 2.3, position: pos,
});

// The names each generator already uses, bound to its own ctx.
function forWorkflow({ prefix, cred, formDescription }) {
  const ctx = { id: nodeId(prefix), cred, formDescription };
  return {
    id: ctx.id,
    formTrigger: (...args) => formTriggerNode(ctx, ...args),
    formPage: (...args) => formPageNode(ctx, ...args),
    formEnd: (...args) => formEndNode(ctx, ...args),
    http: (...args) => httpNode(ctx, ...args),
    wait: (...args) => waitNode(ctx, ...args),
    code: (...args) => codeNode(ctx, ...args),
    sticky: (...args) => stickyNode(ctx, ...args),
    terminal: (...args) => terminalNode(ctx, ...args),
  };
}

function runTable(name) {
  const key = `N8N_${name.toUpperCase()}_TABLE_ID`;
  const id = process.env[key];
  if (id === undefined) return { __rl: true, mode: "name", value: name };
  if (!/^[a-zA-Z0-9_-]+$/.test(id)) throw new Error(`Invalid ${key}`);
  return { __rl: true, mode: "id", value: id };
}

module.exports = { forWorkflow, runTable, ESC, CSS, CSS_NUM, page };
