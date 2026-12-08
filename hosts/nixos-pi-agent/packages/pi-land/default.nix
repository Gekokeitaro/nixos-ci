# pi-land: the deterministic landing step for a factory phase — applies a task's
# work/ onto its clone, commits, pushes and opens the pull request. Built from
# the same ai-tests pin as the harness and coreapi, so the three never disagree
# about the revision they came from. Same shape as packages/coreapi.
{
  pkgs,
  src,
}:
pkgs.buildGoModule {
  pname = "pi-land";
  version = "0.1.0";
  inherit src;
  # `cmd/pi-land` is the whole tool and is `package main`.
  subPackages = ["cmd/pi-land"];
  # go.mod declares no dependency, so there is nothing to vendor: `null` is
  # "no vendorHash", not "unknown".
  vendorHash = null;
  # The tests build fixture repositories with `git`, which the build sandbox
  # does not carry; check-only, so the shipped binary grows nothing.
  nativeCheckInputs = [pkgs.git];
}
