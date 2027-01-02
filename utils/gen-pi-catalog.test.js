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

test("the pi catalogue keeps separate 32k reasoning ids for Glimmer base and DFlash", () => {
  const catalog = require("../hosts/nixos-pi-agent/config/models.json");
  const prefix = "llamacpp/Ora Computing Muse Glimmer 1.5 30B ";
  const glimmer = (c) => c.providers["llama-swap"].models.filter((m) =>
    m.id.startsWith(prefix) && m.id.includes("2.5bpw"));
  const expected = [
    { id: prefix + "Ora 2.5bpw", reasoning: true, contextWindow: 32768 },
    { id: prefix + "DFlash Ora 2.5bpw", reasoning: true, contextWindow: 32768 },
  ];
  assert.deepEqual(glimmer(catalog), expected);
  assert.deepEqual(glimmer(buildCatalog(catalog, [])), expected);
});

test("the pi catalogue lists only the 32k reasoning base for Ora Qwen4", () => {
  const { models } = require("../hosts/nixos-pi-agent/config/models.json").providers["llama-swap"];
  const id = "llamacpp/Ora Computing Qwen4 35B A3B Ora 2.6bpw";
  assert.deepEqual(models.filter((m) => m.id === id || m.id.startsWith(id + ":")), [
    { id, reasoning: true, contextWindow: 32768, thinkingLevelMap: { medium: "high" } },
  ]);
});

test("Ora Qwen4 CORE diagnostics retain the base effort mapping and window on refresh", () => {
  const catalog = require("../hosts/nixos-pi-agent/config/models.json");
  const prefix = "llamacpp/Ora Computing Qwen4 35B A3B ";
  const expected = ["", "DFlash2 ", "MTP "].map((variant) => ({
    id: prefix + variant + "Ora 2.6bpw", reasoning: true, contextWindow: 32768,
    thinkingLevelMap: { medium: "high" },
  }));
  for (const c of [catalog, buildCatalog(catalog, [])]) {
    assert.deepEqual(c.providers["llama-swap"].models.filter((m) =>
      m.id.startsWith(prefix) && m.id.includes("2.6bpw")), expected);
  }
});

test("catalog refresh keeps the effort mapping on its base and aliases only", () => {
  const catalog = structuredClone(staticCatalog);
  catalog.providers["llama-swap"].models[0].thinkingLevelMap = { medium: "high" };
  const { models } = buildCatalog(catalog, served).providers["llama-swap"];
  assert.deepEqual(models.map((m) => m.thinkingLevelMap), [
    { medium: "high" }, { medium: "high" }, { medium: "high" }, undefined,
  ]);
});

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

test("maxTokens travels from the base to its variants, and is absent when the base has none", () => {
  const withCap = {
    providers: {
      "llama-swap": {
        ...staticCatalog.providers["llama-swap"],
        models: [{ id: "llamacpp/Model A", reasoning: true, contextWindow: 65536, maxTokens: 4096 }],
      },
    },
  };
  const out = buildCatalog(withCap, served).providers["llama-swap"];
  assert.equal(out.models[0].maxTokens, 4096);
  assert.equal(out.models[1].maxTokens, 4096);
  const plain = buildCatalog(staticCatalog, served).providers["llama-swap"];
  assert.equal("maxTokens" in plain.models[0], false);
});

test("a variant already in the file is not a base: a second run is idempotent", () => {
  const already = {
    providers: {
      "llama-swap": {
        ...staticCatalog.providers["llama-swap"],
        models: [
          { id: "llamacpp/Model A", reasoning: true, contextWindow: 65536 },
          { id: "llamacpp/Model A:implementer", reasoning: true, contextWindow: 65536 },
        ],
      },
    },
  };
  const out = buildCatalog(already, served).providers["llama-swap"];
  assert.equal(out.models.filter((m) => m.id === "llamacpp/Model A:implementer").length, 1);
  assert.equal(out.models.some((m) => m.id === "llamacpp/Model A:implementer:implementer"), false);
});
