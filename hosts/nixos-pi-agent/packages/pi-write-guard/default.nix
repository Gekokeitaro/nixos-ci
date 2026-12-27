# pi-write-guard: the write/edit path-containment extension for caged runs
# (issue #108). It refuses `write`/`edit` targets outside the SANDBOX_* dirs
# the cage exports, as a legible tool-result block plus a console line.
#
# A store path for the same reason as pi-loop-police: the run user cannot reach
# npm through the fence, so the extension is copied into each agent's
# ~/.pi/agent/extensions/ from the store. Only write-guard.js is installed;
# package.json beside it is not — it exists so `node --test` can import the ESM
# module on the dev host (the repo root carries no package.json, and without
# "type": "module" node would read write-guard.js as CJS). pi's discovery is
# unaffected: jiti parses the ESM syntax regardless.
#
# Fail-open is the design, not an oversight: the cage is the security boundary
# and an extension bug must never break a battery — see the file's header.
{pkgs}:
  pkgs.stdenvNoCC.mkDerivation {
    pname = "pi-write-guard";
    version = "1.0.0";

    src = ./.;

    dontBuild = true;

    installPhase = ''
      runHook preInstall
      install -d $out/extensions
      install -m 0644 ${./write-guard.js} $out/extensions/write-guard.js
      runHook postInstall
    '';
  }