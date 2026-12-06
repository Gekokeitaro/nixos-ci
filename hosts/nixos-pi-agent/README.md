# nixos-pi-agent

Coding-agent session host. Runs `pi-coding-agent` with inference through
OmniRoute; n8n can SSH in and launch sessions.

## Module options

The `piCodingAgent` module (`modules/pi-coding-agent/default.nix`) provides:

| Option | Type | Default | Description |
|---|---|---|---|
| `piCodingAgent.enable` | boolean | `false` | Enables the pi-coding-agent setup |
| `piCodingAgent.modelsPath` | `path` | — | The catalog, with no API key; rendered to `~/.pi/agent/models.json` |
| `piCodingAgent.settingsPath` | `path` | — | Copied to `~/.pi/agent/settings.json` |
| `piCodingAgent.extensions` | `list of path` | `[]` | Extension files symlinked to `~/.pi/agent/extensions/` |
| `piCodingAgent.sopsFile` | `path` | `../../secrets/pi-agent.yaml` | The sops file holding `pi-api-key` |

`modelsPath` and `settingsPath` have no default on purpose: the files live in
the host's `./config/`, not next to the module.

When `enable = true`, the module:

1. Installs `pi-coding-agent` via `environment.systemPackages`, wrapping `pi`
   with `nodejs`, `ripgrep`, and `fd` on `PATH`, and setting
   `NPM_CONFIG_PREFIX`, `PI_SKIP_VERSION_CHECK`, and `PI_TELEMETRY`.
2. Creates `~/.pi/agent/` directories via `systemd.tmpfiles.rules`, and copies
   `settingsPath` → `~/.pi/agent/settings.json` (refreshed by `pi-agent-sync`).
3. Declares `sops.secrets.pi-api-key` at `/run/secrets/pi-api-key` (0400, root)
   and asserts at evaluation that the host has an age key.
4. Renders `~/.pi/agent/models.json` 0400 at boot with `pi-catalog`, which calls
   `modules/catalog`'s `pi-render-catalog`: the public catalog plus the key from
   sops. The run user's copy is rendered by `pi-seed` with the same script.
5. Symlinks each entry in `extensions` into `~/.pi/agent/extensions/`.

## Configuration

**`config/models.json`** — one provider named `llama-swap` pointing at OmniRoute
(`http://192.168.18.28:20128/v1` in [INFRA.md](../../INFRA.md), API `openai-completions`):

| Model id | Context |
|---|---|
| `llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL` | 65536 |
| `llamacpp/Unsloth Gemma 4 12B QAT UD Q4_K_XL` | 65536 |
| `llamacpp/David AU Qwen3.8 27B TBrill 50X RI GSQ RCO IQ3_XXS mtp` | 65536 |
| `llamacpp/Ukisai Swift 1.5 Qwen3.8 27B GSQ RCO IQ3_XXS mtp` | 65536 |

> [!NOTE]
> This file carries **no key**: `apiKey` is `""`. The only copy lives in sops
> (`secrets/pi-agent.yaml`, value `pi-api-key`) and is spliced in at boot by
> `pi-render-catalog`, so adding a model is editing this file and switching.

**`config/settings.json`** — runtime defaults:

- `theme`: `dark`
- `defaultProvider`: `llama-swap`
- `defaultModel`: `llamacpp/Unsloth Qwen3.5 9B UD Q4_K_XL`
- `defaultThinkingLevel`: `medium`
- `packages`: `pi-skills`, `npm:pi-powerline-footer`, `npm:@luxusai/pi-hindsight`,
  `npm:pi-web-access`

## Build

```bash
nixos-rebuild build-image --image-variant lxc --flake .#nixos-pi-agent
```

## Exposed ports

No TCP ports opened. The agent connects outbound to OmniRoute at
`http://192.168.18.28:20128/v1` in [INFRA.md](../../INFRA.md).

## First boot

1. Import the tarball as LXC template in Proxmox and create the container.
2. Ensure the host can reach `192.168.18.28:20128` (OmniRoute) in [INFRA.md](../../INFRA.md).
3. Put the age key at `/var/lib/sops/age/keys.txt` (0400, root) **before** the
   first switch: sops decrypts in activation, and without the key the switch stops
   there. It is the only key `secrets/pi-agent.yaml` needs on this host.
4. Start the container.
5. Confirm `pi --version` works and `~/.pi/agent/models.json` is 0400 with a
   provider in it: `jq -r '.providers["llama-swap"].apiKey | length' ~/.pi/agent/models.json`.

## SSH

```bash
ssh nixos-pi-agent@<IP>
```

## Apply changes

Remote:

```bash
nixos-rebuild switch --flake .#nixos-pi-agent --target-host <user>@<ip> --elevate=sudo
```

Inside the container:

```bash
sudo nixos-rebuild switch --flake .#nixos-pi-agent
```

## Notes

- The run side — the `pi-runner` account, the seeded harness and the network fence —
  lives in `modules/pi-runner/default.nix` and is described in
  [AGENTS.md](AGENTS.md); its open work is in [TASKS.md](../../TASKS.md).
- This host is not covered by the automatic `llamaswap-rocm` deployment
  workflow; apply it manually.
- `pi extensions install` may still hit npm permission issues inside the LXC.
  Prefer declaring packages in `settings.json` or symlinking files through
  `piCodingAgent.extensions`.
