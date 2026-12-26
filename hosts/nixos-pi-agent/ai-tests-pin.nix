# The ai-tests pin: one `rev` and one SRI for the `fetchgit` checkout, shared by
# the host configuration and the `ai-tests-harness` flake package so neither
# restates the URL or the revision.
{
  pkgs,
  rev ? "b5437a9672a87b1d1c3a3eefc79b88706a896aab",
}: {
  inherit rev;
  src = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/ai-tasks-tests.git";
    inherit rev;
    # No submodules, which is what `nix-prefetch-git` assumes when it hashes the checkout.
    fetchSubmodules = false;
    hash = "sha256-HiQmXJIg6POZrCqnzoFgLOixPHTgQQWJwu8iyjcHcTE=";
  };
}
