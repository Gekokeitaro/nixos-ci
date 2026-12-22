// Exercise the generator CLIs against the same CSV headers used to create the tables.
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

assert.ok(process.env.N8N_OUT, "Run via n8n/check.sh with a temporary output directory");
const build = fs.readFileSync(path.join(__dirname, "../packages/n8n-workflows/default.nix"), "utf8");
for (const [kind, id, writers] of [["core", "qWX0VLboW2mfPQxE", 1], ["bench", "biBLyebN7xLi9EhC", 4]]) {
  const dir = path.join(__dirname, `${kind}api`);
  const table = `${kind}_runs`;
  const columns = fs.readFileSync(path.join(dir, `${table}.csv`), "utf8").split(/\r?\n/)[0].split(",");
  const key = `N8N_${kind.toUpperCase()}_RUNS_TABLE_ID`;
  const command = `N8N_OUT=$out ${key}=${id} node n8n/${kind}api/gen-${kind}-workflows.js`;
  assert.ok(build.split(/\r?\n/).some(line => line.trim() === command), `Missing package command: ${command}`);
  const env = { ...process.env };
  delete env[key];
  for (const [mode, value] of [["name", table], ["id", id], ["id", "bad id"]]) {
    if (mode === "id") env[key] = value;
    const result = spawnSync(process.execPath, [path.join(dir, `gen-${kind}-workflows.js`)], { env, encoding: "utf8" });
    if (value === "bad id") {
      assert.equal(result.status, 1);
      assert.ok(result.stderr.includes(key));
      continue;
    }
    assert.equal(result.status, 0, result.stderr);
    const workflow = JSON.parse(fs.readFileSync(path.join(env.N8N_OUT, `${kind}api.json`), "utf8"));
    assert.equal(workflow.active, false);
    const tables = workflow.nodes.filter(n => n.type === "n8n-nodes-base.dataTable").map(n => n.parameters);
    assert.equal(tables.filter(t => t.operation === "get").length, 1);
    assert.equal(tables.filter(t => t.operation === "insert").length, writers);
    for (const t of tables) {
      assert.deepEqual(t.dataTableId, { __rl: true, mode, value });
      if (t.operation === "insert") {
        assert.deepEqual(t.columns.value, Object.fromEntries(columns.map(c => [c, `={{ $json.${c} }}`])));
      }
    }
  }
}
