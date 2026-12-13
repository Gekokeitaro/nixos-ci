# The run API n8n calls, built from the same ai-tests pin as the harness it execs:
# one repository, one revision, so a run the API starts is a `pi-run` of the harness
# revision the host seeded. Same shape as llamaswap-lxc's packages/benchapi.
{
  pkgs,
  src,
}:
pkgs.buildGoModule {
  pname = "coreapi";
  version = "0.1.0";
  inherit src;
  # `cmd/coreapi` is the whole service and is `package main`.
  subPackages = ["cmd/coreapi"];
  # The shared module (`runapi`) is committed as `vendor/`: it is a GitLab dependency the build
  # must not fetch. A vendor directory in the source means there is nothing to hash — `null` is
  # "no vendorHash", not "unknown".
  vendorHash = null;
}
