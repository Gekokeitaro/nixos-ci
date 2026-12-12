set -euo pipefail

root=@ROOT@
export PATH=@CAGE_PATH@:$PATH

# pi-guard mounts `$HOME/.pi/agent` as an overlay; for the run user that is the seeded agent
# dir, so HOME is pinned to the run root whoever calls this.
export HOME=$root

# The three dirs run.sh hands pi-guard per test, fixed here so a session stays reopenable
# (`pi --session-dir …/sessions --session …`) after the command ends. PI_CAGE_ROOT moves the
# whole cage for a caller that wants its own.
cage=${PI_CAGE_ROOT:-$root/cage}
mkdir -p "$cage/work" "$cage/sessions" "$cage/tmp"
export SANDBOX_WORK=$cage/work
export SANDBOX_SESSIONS=$cage/sessions
export SANDBOX_TMP=$cage/tmp

exec @HARNESS@/battery/bin/pi-guard "$@"
