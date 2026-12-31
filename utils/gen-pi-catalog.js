// buildCatalog: the pi catalogue from what llama-swap serves.
// The base list (order, flags, windows) is the committed file; its role aliases are
// read from the served /v1/models, so the catalogue carries exact ids instead of
// relying on pi's fallback for `:role`.
function buildCatalog(staticCatalog, served) {
  const provider = staticCatalog.providers["llama-swap"];
  const servedBases = new Map();
  for (const m of served.data || served) {
    const l = (m.meta && m.meta.llamaswap) || {};
    if (l.type === "model" || (!l.type && !String(m.id).includes(":"))) servedBases.set(m.id, m);
  }
  const models = [];
  for (const base of provider.models) {
    const name = base.id.replace(/^llamacpp\//, "");
    // The file holds the generated variants too; only a bare id is a base, or a second
    // run would append every alias again.
    if (name.includes(":")) continue;
    const extra = base.maxTokens ? { maxTokens: base.maxTokens } : {};
    if (base.thinkingLevelMap) extra.thinkingLevelMap = base.thinkingLevelMap;
    models.push({ id: base.id, reasoning: !!base.reasoning, contextWindow: base.contextWindow, ...extra });
    const s = servedBases.get(name);
    if (!s) continue;
    for (const alias of (s.meta.llamaswap.aliases || [])) {
      if (!alias.startsWith(name + ":")) continue;
      models.push({
        id: "llamacpp/" + alias,
        reasoning: !!base.reasoning,
        contextWindow: base.contextWindow,
        ...extra,
      });
    }
  }
  return { providers: { "llama-swap": { ...provider, models } } };
}

module.exports = { buildCatalog };

if (require.main === module) {
  const url = process.argv[2];
  if (!url) {
    console.error("usage: node gen-pi-catalog.js <url of /v1/models>");
    process.exit(2);
  }
  const fs = require("node:fs");
  const path = require("node:path");
  const file = path.join(__dirname, "..", "hosts", "nixos-pi-agent", "config", "models.json");
  const staticCatalog = JSON.parse(fs.readFileSync(file, "utf8"));
  fetch(url)
    .then((r) => {
      if (!r.ok) throw new Error(`${url}: ${r.status}`);
      return r.json();
    })
    .then((served) => {
      const catalog = buildCatalog(staticCatalog, served);
      fs.writeFileSync(file, JSON.stringify(catalog, null, 2) + "\n");
      console.log(`${file}: ${catalog.providers["llama-swap"].models.length} ids`);
    })
    .catch((e) => {
      console.error(`gen-pi-catalog: ${e.message}`);
      process.exit(1);
    });
}
