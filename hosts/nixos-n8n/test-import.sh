#!/usr/bin/env bash
# Run the unit's Bash with real jq, a local workflow and a scripted HTTP peer.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
echo fixture > "$tmp/key"
echo '{"id":"FqUHrs9xouzxrTtf"}' > "$tmp/workflow.json"
sed -n "/^    text = ''$/,/^    '';\$/p" "$(dirname "$0")/configuration.nix" |
  sed '1d;$d;s|keyfile=.*|keyfile=$tmp/key|;s|/var/lib/n8n/workflows|$tmp|g' > "$tmp/import"

sleep() { :; }
put_workflow() {
  [[ $1 == *' -X PUT '* ]] || exit 1
  echo PUT >> "$tmp/trace"
  if [[ $(wc -l < "$tmp/trace") -lt 4 || $scenario == rejected ]]; then
    status=404; body='Cannot PUT /api/v1/workflows/FqUHrs9xouzxrTtf'
  else
    body='{"activeVersionId":"published"}'
  fi
}
curl() {
  local url=${!#} args=" $* " body status=200
  while [[ $1 != -o ]]; do shift; done
  case "$url" in
    */healthz) body='{"status":"ok"}' ;;
    */api/v1/workflows?limit=1)
      [[ $args == *' X-N8N-API-KEY: fixture '* ]] || exit 1
      echo GET >> "$tmp/trace"
      case "$scenario:$(wc -l < "$tmp/trace")" in
        denied:*) status=401; body='{}' ;;
        down:*|*:1) status=404; body='Cannot GET' ;;
        *:2) body='n8n is starting up. Please wait' ;;
        *) body='{"data":[]}' ;;
      esac ;;
    */api/v1/workflows/FqUHrs9xouzxrTtf)
      put_workflow "$args" ;;
    *) echo unexpected >> "$tmp/trace"; exit 1 ;;
  esac
  echo "$body" > "$2"
  echo "$status"
}
export -f curl sleep put_workflow
for scenario in ready denied down rejected; do
  : > "$tmp/trace"
  rc=0
  scenario=$scenario timeout 5 bash "$tmp/import" > "$tmp/log" 2>&1 || rc=$?
  trace=$(paste -sd, "$tmp/trace")
  case "$scenario:$rc:$trace" in
    ready:0:GET,GET,GET,PUT|denied:1:GET|rejected:1:GET,GET,GET,PUT) ;;
    down:1:GET,GET,*) [[ $trace != *PUT* ]] || exit 1 ;;
    *) cat "$tmp/log"; echo "$scenario: exit $rc, calls: $trace"; exit 1 ;;
  esac
  echo "$scenario: ok"
done
