# The only file of this package with values that change on an upgrade.
# Written whole by `nix run .#update-llama-cpp`, never edited value by value.
{
  version = "v1.2.0";
  # Commit behind the tag, not the tag: llama.cpp tags are annotated.
  rev = "7b923e60af99239b876f33c192b736623ab573cf";
  hash = "sha256-lXTHl74vx6vzPJnHvajH0CCKd9y0rUM7KJZzZm7UmmM=";
  npmHash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
  # Upstream build number of that commit, from the release's nightly-tag.txt.
  buildNumber = "b13368";
  # Directory the web UI is built from at this commit; checked over the
  # network above, because the package cannot check it without recursing.
  uiPath = "ui/apps/chat";
}
