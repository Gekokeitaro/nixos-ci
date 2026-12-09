# The CLI tools every host carries for its maintenance user, in one canonical
# order. A host's own tools go in `extra`, appended after the base five and kept
# in the order the host lists them; the evaluated package set is what matters,
# the order is a convention, not a per-host contract.
{pkgs, extra ? []}:
  with pkgs;
  [
    tree
    git
    curl
    wget
    # fast file transfer between machines without an intermediate server
    magic-wormhole
  ]
  ++ extra
