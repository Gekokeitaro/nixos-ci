# The API n8n calls, built from the same pin as the scripts: one repository, one revision, so a
# run the API starts execs the argv the instrument scripts in the same closure accept.
{
  pkgs,
  llamaBenchRunner,
}:
pkgs.buildGoModule {
  pname = "benchapi";
  version = "0.1.0";
  src = llamaBenchRunner;
  # `cmd/benchapi` is the whole service and is `package main`; it is the only command in the repo.
  subPackages = ["cmd/benchapi"];
  # The module declares no dependency, so there is nothing to vendor: `null` is "no vendorHash",
  # not "unknown".
  vendorHash = null;
}
