# The ai-tests pin: one `rev` and one SRI for the `fetchgit` checkout, shared by
# the host configuration and the `ai-tests-harness` flake package so neither
# restates the URL or the revision.
{
  pkgs,
  rev ? "6667332fef0c9add2c8cc5f689922e13e31a1964",
}: {
  inherit rev;
  src = pkgs.fetchgit {
    url = "https://gitlab.com/Gekokeitaro/ai-tasks-tests.git";
    inherit rev;
    # No submodules, which is what `nix-prefetch-git` assumes when it hashes the checkout.
    fetchSubmodules = false;
    hash = "sha256-sm2vGxJVgITlB5hoxwBWGgOXOrWpArstq6TPqXQlLKE=";
  };
}
