const assert = require("node:assert/strict");
const test = require("node:test");
const { buildCatalog } = require("./gen-pi-catalog.js");

const staticCatalog = {
  providers: {
    "llama-swap": {
      baseUrl: "http://gateway/v1",
      api: "openai-completions",
      apiKey: "",
      models: [
        { id: "llamacpp/Model A", reasoning: true, contextWindow: 65536 },
        { id: "llamacpp/Model B", reasoning: false, contextWindow: 32768 },
      ],
    },
  },
};

const served = {
  data: [
    { id: "Model A", meta: { llamaswap: { type: "model", aliases: ["Model A:implementer", "Model A:reviewer"] } } },
    { id: "Model A:implementer", meta: { llamaswap: { modelID: "Model A", type: "alias" } } },
    { id: "Model B", meta: { llamaswap: { type: "model" } } },
    { id: "Model C", meta: { llamaswap: { type: "model", aliases: ["Model C:implementer"] } } },
  ],
};

test("a base keeps its order, flags and window, and gains the served aliases", () => {
  const out = buildCatalog(staticCatalog, served).providers["llama-swap"];
  assert.equal(out.models[0].id, "llamacpp/Model A");
  assert.deepEqual(out.models.map((m) => m.id), [
    "llamacpp/Model A",
    "llamacpp/Model A:implementer",
    "llamacpp/Model A:reviewer",
    "llamacpp/Model B",
  ]);
  assert.equal(out.models[1].contextWindow, 65536);
  assert.equal(out.models[1].reasoning, true);
  assert.equal(out.models[3].contextWindow, 32768);
  assert.equal(out.models[3].reasoning, false);
});

test("a served model the catalogue does not list is not invented, and the provider fields stay", () => {
  const out = buildCatalog(staticCatalog, served).providers["llama-swap"];
  assert.equal(out.baseUrl, "http://gateway/v1");
  assert.equal(out.models.some((m) => m.id.includes("Model C")), false);
});

test("an alias entry is never read as a base", () => {
  const out = buildCatalog(staticCatalog, served).providers["llama-swap"];
  assert.equal(out.models.filter((m) => m.id === "llamacpp/Model A:implementer").length, 1);
});
