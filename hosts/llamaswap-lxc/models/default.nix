{pkgs, llama-server}: let
  lib = pkgs.lib;

  # The shared fragments, imported here and nowhere else: every model file
  # receives them as `modelLib`. It takes `pkgs` for the pinned chat template.
  modelLib = import ./lib {inherit pkgs;};

  # One model per .nix file; archived/ is a directory and does not count.
  isModelFile = name: type:
    type == "regular"
    && name != "default.nix"
    && lib.hasSuffix ".nix" name;

  modelFiles = lib.filterAttrs isModelFile (builtins.readDir ./.);

  modelSets = lib.mapAttrsToList
    (name: _: import (./. + "/${name}") {inherit llama-server modelLib;})
    modelFiles;

  # The library owns the constants every entry shares: `ttl` is applied here, and a
  # model file that needs another value still overrides it with `//`.
  models = lib.mapAttrs
    (_: cfg: {ttl = modelLib.defaults.ttl;} // cfg)
    (lib.foldl' lib.attrsets.unionOfDisjoint {} modelSets);

  # Poka-yoke: the same rules the library states, applied to every entry. A failure
  # is a list of the offending ids, so the deploy stops at evaluation, not at a load.
  problems = lib.concatLists (lib.mapAttrsToList modelLib.checkModel models);
in
  if problems == []
  then models
  else throw ("llama-swap model poka-yoke:\n" + lib.concatStringsSep "\n" problems)
