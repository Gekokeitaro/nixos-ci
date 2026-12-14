#!/usr/bin/env bash
# A credential must not sit in a log. This scans the journal (on stdin) and the run consoles under
# each directory it is given, and names the source and the line — never the value, because a report
# that quotes the secret is the second leak.
#
#   journalctl --since "-24 h" -o cat | audit-logs.sh /var/lib/pi-agent/runs /var/lib/coreapi/runs
#
# Exit: 0 clean, 1 a shape found, 2 usage.
set -euo pipefail

SHAPES='(eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|AGE-SECRET-KEY-1[0-9A-Z]{20,}|-----BEGIN (OPENSSH|RSA|EC|PGP) PRIVATE KEY-----|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{20,}|glpat-[A-Za-z0-9_-]{20,})'

tmp=$(mktemp)
findings=$(mktemp)
trap 'rm -f "$tmp" "$findings"' EXIT
cat > "$tmp"

# scan <label> <file>: append "<label>:<line>" for every hit, never the content.
scan() {
  grep -nEI "$SHAPES" "$2" 2>/dev/null | cut -d: -f1 | sed "s|^|$1:|" >> "$findings" || true
}

scan journal "$tmp"
for dir in "$@"; do
  [ -d "$dir" ] || continue
  while IFS= read -r file; do
    scan "${file#"$dir"/}" "$file"
  done < <(find "$dir" -type f -size -4M 2>/dev/null)
done

if [ -s "$findings" ]; then
  sort -u "$findings" | while IFS= read -r hit; do
    echo "$hit: a credential shape" >&2
  done
  echo "audit-logs: FAIL — a credential shape is in a log. Rotate it and find what printed it." >&2
  exit 1
fi
echo "audit-logs: OK — no credential shape in the journal or the run consoles"
