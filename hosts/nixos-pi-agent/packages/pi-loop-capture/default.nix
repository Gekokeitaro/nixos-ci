# pi-loop-capture: the HOOK_CMD pi-loop-police runs per detection. The script
# appends the payload to loop-events.jsonl beside the session and snapshots the
# session file before loop-police's recovery rewrite lands — the evidence
# handoff-recovery.md §2 asks a degenerated run folder to hold.
#
# Node, not bash+jq: `pi` already needs node on PATH, and the script's whole job
# is JSON in, two files out. The wrapper puts it on PATH as
# bin/pi-loop-capture; configuration.nix names it in loop-police.json's HOOK_CMD.
{pkgs}:
  pkgs.writeShellScriptBin "pi-loop-capture" ''
    exec ${pkgs.nodejs}/bin/node ${./pi-loop-capture.mjs} "$@"
  ''
