# The five workflow JSONs the n8n host imports, built from the generators in `n8n/`: generated, not
# committed, so the generator is the schema and a hand edit cannot survive a rebuild.
{
  pkgs,
  ...
}:
pkgs.runCommand "n8n-workflows" {
  nativeBuildInputs = [pkgs.nodejs];
} ''
  mkdir -p $out
  cp -r ${../../n8n} n8n
  chmod -R u+w n8n
  N8N_OUT=$out N8N_CORE_RUNS_TABLE_ID=qWX0VLboW2mfPQxE node n8n/coreapi/gen-core-workflows.js
  N8N_OUT=$out N8N_BENCH_RUNS_TABLE_ID=biBLyebN7xLi9EhC node n8n/benchapi/gen-bench-workflows.js
  # The door, the reconcile and the curator are exported from the instance, not generated: they are
  # source and ship beside the two the generators emit.
  cp n8n/coreapi/core-run.json n8n/coreapi/core-reconcile.json n8n/coreapi/core-curator.json $out/
''
