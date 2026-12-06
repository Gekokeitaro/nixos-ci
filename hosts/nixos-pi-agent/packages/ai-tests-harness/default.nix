# The ai-tests harness as a read-only store path, built from the pinned `fetchgit`
# checkout: `battery/` beside the `node_modules` its evaluators resolve through
# `NODE_PATH` (`run.sh` sets it to `dirname $ROOT`/node_modules), the revision
# `run.sh` reports when the tree has no `.git`, and `runs` as a symlink to the
# writable run root — a store path cannot hold results.
#
# `pnpmDeps` is a fixed-output derivation like the `fetchgit` pin: its hash is
# not known from here and needs `nix` to compute. `lib.fakeHash` fails the build
# with the real value in the mismatch error; the prefetch command is in this
# host's AGENTS.md.
{
  pkgs,
  src,
  rev,
}: let
  lib = pkgs.lib;
  pnpm = pkgs.pnpm_10;
in pkgs.stdenv.mkDerivation (finalAttrs: {
  pname = "ai-tests-harness";
  version = rev;

  inherit src;

  nativeBuildInputs = [
    pkgs.nodejs
    pnpm
    pkgs.pnpmConfigHook
  ];

  pnpmDeps = pkgs.fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    inherit pnpm;
    fetcherVersion = 3;
    hash = "sha256-6islqdYLwN2Pg7YCSRQ+VwXflvy4wwQM1CQ1hKo61fo=";
  };

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r battery $out/battery
    cp -r node_modules $out/node_modules
    # git records bin/pi-guard 100644 and the store serves it 0444; GUARD=1 execs it.
    chmod +x $out/battery/bin/pi-guard
    patchShebangs $out/battery/bin
    # run.sh reads REVISION beside itself when the tree has no .git, which a store path never has.
    printf '%s\n' ${rev} >$out/battery/REVISION
    # run.sh writes runs/<model>…/ beside itself; the store is read-only, so the link points at
    # the run root this host owns. The path is the piRunner contract, not a free choice.
    ln -s /var/lib/pi-agent/runs $out/battery/runs
    runHook postInstall
  '';
})
