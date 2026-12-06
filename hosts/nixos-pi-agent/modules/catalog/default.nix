# The one place that turns the public catalog into the file `pi` reads.
#
# The catalog in this repository carries no key — a model is added by editing `config/models.json` and
# switching — and the key lives in sops. Something has to splice the two together per home, and there
# are two homes: the login user's `~/.pi/agent/models.json` and the run user's. Written twice, the
# copies would drift in exactly the checks that catch a key which never landed, so the checks live
# here, once, and each service says who owns the result and where it goes.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piCatalog;
in {
  options.piCatalog = {
    apiKeyPath = lib.mkOption {
      type = lib.types.str;
      default = "/run/secrets/pi-api-key";
      description = "Where sops installs the OmniRoute key.";
    };

    render = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = ''
        The `pi-render-catalog` script: `SOURCE SETTINGS OWNER GROUP DEST`. Writes DEST 0400 owned by
        OWNER:GROUP, and exits non-zero with the reason when the key or the catalog cannot be used.
      '';
    };
  };

  config.piCatalog.render = pkgs.writeShellScriptBin "pi-render-catalog" ''
    set -euo pipefail
    # Self-contained: the caller is a oneshot unit whose `defaultPath` carries neither jq nor install.
    export PATH=${lib.makeBinPath [pkgs.jq pkgs.coreutils]}:$PATH

    if [ "$#" -ne 5 ]; then
      echo "usage: pi-render-catalog SOURCE SETTINGS OWNER GROUP DEST" >&2
      exit 2
    fi
    src=$1 settings=$2 owner=$3 group=$4 dest=$5
    key=${cfg.apiKeyPath}

    [ -s "$key" ] || { echo "pi-render-catalog: $key is empty" >&2; exit 1; }

    # Checked in the source and by name: assigning a key into a provider that is not there would
    # create it and hide the mistake, right up to the first prompt with no provider.
    jq -e '.providers["llama-swap"]' "$src" >/dev/null ||
      { echo "pi-render-catalog: $src has no llama-swap provider" >&2; exit 1; }

    # 0077 so the file never exists with the key readable, not even for the length of the copy.
    (umask 077; jq --arg k "$(cat "$key")" '.providers["llama-swap"].apiKey = $k' "$src" > "$dest.new")
    install -o "$owner" -g "$group" -m 0400 "$dest.new" "$dest"
    rm -f "$dest.new"

    # Read back what landed, not the inputs: a mistyped path, a catalog that lost its provider or a
    # key that did not arrive otherwise surface at the first prompt — or hours later as rows that
    # read like a model fault, which is the same information, much later and misattributed.
    jq -e . "$dest" >/dev/null ||
      { echo "pi-render-catalog: $dest is not valid JSON" >&2; exit 1; }
    prov=$(jq -r '.defaultProvider // "llama-swap"' "$settings")
    jq -e --arg p "$prov" '.providers[$p]' "$dest" >/dev/null ||
      { echo "pi-render-catalog: $settings wants provider '$prov', absent from $dest" >&2; exit 1; }
    jq -e --arg p "$prov" '(.providers[$p].apiKey | length) > 0' "$dest" >/dev/null ||
      { echo "pi-render-catalog: provider '$prov' in $dest has an empty apiKey; the sops key did not land" >&2; exit 1; }
  '';
}
