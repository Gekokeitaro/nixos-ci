#!/usr/bin/env bash
# Keeps the newest N backups in a directory and deletes the rest. Names carry an ISO date, so the
# sort is the age: `n8n-2026-12-14.dump`, `forgejo-2026-12-14.db`. A file that does not match the
# pattern is never touched — a stray README in the directory is not a backup.
#
#   prune-backups.sh <dir> <keep> [glob]
#
# Exit: 0 done (deleted or not), 1 the directory is missing, 2 usage.
set -euo pipefail

dir=${1:-}
keep=${2:-}
glob=${3:-*.dump*}

if [ -z "$dir" ] || [ -z "$keep" ]; then
  echo "usage: prune-backups.sh <dir> <keep> [glob]" >&2
  exit 2
fi
if [ ! -d "$dir" ]; then
  echo "prune-backups: $dir is not a directory" >&2
  exit 1
fi
case "$keep" in
  ''|*[!0-9]*) echo "prune-backups: keep must be a number, got '$keep'" >&2; exit 2 ;;
esac

# Sorted by name, oldest first; the glob is deliberately unquoted so it expands inside the loop's
# working directory.
cd "$dir"
mapfile -t files < <(compgen -G "$glob" | sort)
total=${#files[@]}
if [ "$total" -le "$keep" ]; then
  echo "prune-backups: $total file(s), nothing to delete"
  exit 0
fi

for ((i = 0; i < total - keep; i++)); do
  echo "prune-backups: removing ${files[i]}"
  rm -f -- "${files[i]}"
done
