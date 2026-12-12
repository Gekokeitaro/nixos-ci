gateway=@GATEWAY@
port=@PORT@
denied=(192.168.18.11:8080 1.1.1.1:53)
closed_ports=("$gateway:22")
loopback=(127.0.0.1:22 ::1:22)

fail() {
  echo "fence: NOT in place ($1)" >&2
  exit 1
}
# A refused connection answers at once; a dropped one waits out the timeout, which is why the
# chain rejects instead of dropping: a closed door must read as closed, not as a slow model.
# Absolute paths on purpose: the unit runs this with `setpriv --reset-env`, and a probe that
# cannot find `timeout` reports "the gateway is unreachable" — a false failure that has now
# hidden the truth twice (a transient unit's PATH, and this very check).
probe() { @COREUTILS@/bin/timeout 3 @BASH@/bin/bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null; }
# The gateway probe is the one that can fail on a blip — a 3 s window during a switch once did,
# and took the deploy and `coreapi` down with it. Retried; the denials below are not retried in
# that direction, because one connection is already the failure.
probe_retry() {
  for _ in 1 2 3; do
    probe "$1" "$2" && return 0
    @COREUTILS@/bin/sleep 2
  done
  return 1
}

probe_retry "$gateway" "$port" ||
  fail "$gateway:$port is unreachable: a run could not reach its model"
for d in "${denied[@]}"; do
  probe "${d%:*}" "${d##*:}" && fail "$d answers: this uid is not fenced"
done
# The gateway on any other port: the chain allows 20128 alone, and a rule that allowed the
# whole address would otherwise pass every check above.
for d in "${closed_ports[@]}"; do
  probe "${d%:*}" "${d##*:}" && fail "$d answers: the fence allows the gateway on more than $port"
done
# Loopback, both families: proves the accepts sit above the reject, and that the v6 chain did
# not take loopback with it.
for d in "${loopback[@]}"; do
  probe "${d%:*}" "${d##*:}" || fail "$d is closed: loopback must stay open inside the fence"
done
echo "fence: pi-runner -> $gateway:$port, everything else refused (loopback open, IPv6 closed but ::1)"
