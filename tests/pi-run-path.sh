#!/usr/bin/env bash
# Check the installed launcher without starting a run or inheriting login tools.
set -eu
launcher=${1:-/run/current-system/sw/bin/pi-run}
PATH=$(sed -n 's/^export PATH=//p' "$launcher")
diff -u /dev/null /dev/null
status=0
patch=$(printf 'edited\n' | diff -u /dev/null -) || status=$?
[[ $status == 1 && $patch == *'+edited'* ]]
