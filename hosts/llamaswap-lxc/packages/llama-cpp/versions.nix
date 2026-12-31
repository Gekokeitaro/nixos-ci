# The only file of this package with values that change on an upgrade.
# Written whole by `nix run .#update-llama-cpp`, never edited value by value.
{
  version = "v1.3.0";
  # Commit behind the tag, not the tag: llama.cpp tags are annotated.
  rev = "f1abd29bce8675f9c57a8d970e8a520b37f87b2a";
  hash = "sha256-h7o+Qi2pXOkMe6YQvmqg9EGJySmdNjEYKx1j+r6+dcA=";
  npmHash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
  # Upstream build number of that commit, from the release's nightly-tag.txt.
  buildNumber = "b13865";
  # Directory the web UI is built from at this commit; checked over the
  # network above, because the package cannot check it without recursing.
  uiPath = "ui/apps/chat";
}
