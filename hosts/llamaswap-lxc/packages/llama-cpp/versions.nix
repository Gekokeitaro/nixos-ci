# The only file of this package with values that change on an upgrade.
# Written whole by `nix run .#update-llama-cpp`, never edited value by value.
{
  version = "v1.1.1";
  # Commit behind the tag, not the tag: llama.cpp tags are annotated.
  rev = "1579b02545274244eb159d204218d8dfab37baf0";
  hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
  npmHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
  # Upstream build number of that commit, from the release's nightly-tag.txt.
  buildNumber = "b12977";
  # Directory the web UI is built from at this commit; checked over the
  # network above, because the package cannot check it without recursing.
  uiPath = "ui/apps/chat";
}
