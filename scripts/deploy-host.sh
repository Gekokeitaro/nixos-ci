#!/usr/bin/env bash
set -euo pipefail

host=$1
target="$host@$2"
case "$host" in
    nixos-hindsight) action=switch ;;
    nixos-ci|nixos-forgejo) action=boot ;;
    *) exit 2 ;;
esac

HOME=$(mktemp -d)
export HOME
trap 'rm -rf "$HOME"' EXIT
key=/run/credentials/forgejo-runner-ci.service/deploykey
opts=(-i "$key" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10
      -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$HOME/known_hosts")
export NIX_SSHOPTS="${opts[*]}"
remote() { ssh "${opts[@]}" "$target" "$@"; }

if ! remote 'sudo -n true'; then
    echo "::error::Check SSH and passwordless sudo on $target. Bootstrap deployRunner once (README.md)." >&2
    exit 1
fi

expected=$(nix eval --raw ".#nixosConfigurations.$host.config.system.build.toplevel.outPath")
[[ $expected == /nix/store/* ]]
echo "Expected generation: $expected"
if [[ $action == boot ]]; then
    [[ $(remote 'readlink /sbin/init') == /nix/var/nix/profiles/system/init ]] || {
        echo "::error::Fix the LXC init link before staging." >&2
        exit 1
    }
fi
nixos-rebuild "$action" --flake ".#$host" --target-host "$target" --elevate=sudo

if [[ $action == boot ]]; then
    [[ $(remote 'readlink -f /nix/var/nix/profiles/system') == "$expected" ]]
    [[ $(remote 'readlink -f /sbin/init') == "$expected/init" ]]
    remote 'test -x /sbin/init'
    echo "STAGED ONLY: $expected. Reboot $host manually after this job and verify per README.md."
    exit 0
fi

[[ $(remote 'readlink -f /run/current-system') == "$expected" ]]
for attempt in {1..30}; do
    if status=$(remote 'curl -sS --max-time 5 -o /dev/null -w "%{http_code}" http://127.0.0.1:8888/health') &&
        [[ $status == 200 ]]; then
        echo "Hindsight ready: $expected"
        exit 0
    fi
    sleep 5
done
echo "::error::Hindsight did not return HTTP 200 on /health." >&2
exit 1
