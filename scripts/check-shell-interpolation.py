#!/usr/bin/env python3
"""Only values the door has validated may reach a shell command.

The door (`core-run.json`) builds its SSH commands by substituting `{{ … }}` into a shell string.
The `Evento` code node is the layer that decides what those values are; this gate is what keeps a
later node from interpolating something `Evento` never saw.

Two shapes pass:

- a field in `SAFE_FIELDS`, which is validated by `Evento` (repo, task, clone_url, number,
  linked_issue, linked_issues) or produced by our own services (pr, run_id, state, blocked);
- an expression that sanitises the value inline, in single quotes, with `replace(` — the older
  shape, accepted so it is counted instead of forbidden, until it is folded into `Evento`.

Anything else fails, and names the node.

    check-shell-interpolation.py [--report] <workflow.json> …

Exit: 0 clean, 1 a raw interpolation, 2 usage.
"""

import json
import re
import sys

# Field -> where it is constrained. `Evento` is `n8n/coreapi/core-run.json`.
SAFE_FIELDS = {
    "task": "Evento: safeTask ^[A-Za-z0-9_.-]+$",
    "repo": "Evento: safeRepo ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$",
    "clone_url": "Evento: safeClone ^https?://[A-Za-z0-9._:/-]+$",
    # `number` is here because `Evento` refuses a delivery that carries a non-integer: the guard runs
    # before every decision (measured 2026-12-14, `check-code-nodes.js`).
    "number": "Evento: Number.isInteger, checked before every branch",
    "linked_issue": "Evento: parsed from /Closes #(\\d+)/",
    "linked_issues": "Evento: parsed from /Closes #(\\d+)/, comma-joined",
    "pr": "the land's own output: the number pi-land opened",
    "run_id": "coreapi's run id: ^\\d{8}T\\d{6}Z-[0-9a-f]{6}$",
    "state": "coreapi's state, a closed list",
    "blocked": "coreapi's refusal reason",
}

EXPRESSION = re.compile(r"\{\{(.*?)\}\}", re.S)
FIELD = re.compile(r"json\.([A-Za-z_][A-Za-z0-9_]*)")


def shell_commands(data):
    for node in data.get("nodes", []):
        command = (node.get("parameters") or {}).get("command")
        if isinstance(command, str):
            yield node.get("name", "?"), command


def field_expressions(data):
    for name, command in shell_commands(data):
        for expression in EXPRESSION.findall(command):
            fields = FIELD.findall(expression)
            if fields:
                yield name, expression, fields


def scan(path):
    """Return (checked, inline_sanitised, findings) for one workflow file."""
    data = json.loads(open(path, encoding="utf-8").read())
    checked = sanitised = 0
    findings = []
    for name, expression, fields in field_expressions(data):
        checked += 1
        if set(fields).issubset(SAFE_FIELDS):
            continue
        if "replace(" in expression:
            sanitised += 1
            continue
        findings.append((name, fields, expression.strip()[:90]))
    return checked, sanitised, findings


def report_workflow(path):
    checked, sanitised, findings = scan(path)
    print(f"{path}: {checked} shell expressions, {sanitised} sanitised inline, {len(findings)} raw")
    for node, fields, expression in findings:
        print(f"  {path}: {node}: {', '.join(fields)} is not validated at the door: {expression}")
    return len(findings)


def check_workflows(paths, report):
    raw = sum(report_workflow(path) for path in paths)
    if raw and not report:
        print("check-shell-interpolation: FAIL — validate the field in `Evento` or quote it inline.", file=sys.stderr)
        return 1
    return 0


def main(argv):
    paths = [a for a in argv[1:] if not a.startswith("-")]
    if not paths:
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    return check_workflows(paths, "--report" in argv)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
