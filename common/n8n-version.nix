# The n8n main image and its task runners must carry the same version, and they run on two
# different hosts: n8n refuses a runner whose version differs, and nothing else in the tree ties
# the two together. `:stable` tied them to when each host last pulled it — on 2026-12-09 both
# happened to resolve to 2.38.7, which is luck, not a decision.
#
# One value, imported by both hosts, so a bump is one line and the pair cannot drift. A bump is a
# deliberate act: read the release notes, change the version, rebuild both hosts, and check that
# n8n shows the runner connected (Settings → Runners) before trusting a workflow.
{
  version = "2.50.20";
}
