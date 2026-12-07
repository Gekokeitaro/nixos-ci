{pkgs}:
pkgs.writeShellApplication {
  name = "update-ai-tests";
  runtimeInputs = with pkgs; [coreutils gawk git gnused jq nix-prefetch-git];
  text = ''
    REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
    TARGET_FILE="$REPO_ROOT/hosts/nixos-pi-agent/configuration.nix"
    REPO_URL="https://gitlab.com/Gekokeitaro/ai-tasks-tests.git"
    BRANCH="main"

    if [ ! -f "$TARGET_FILE" ]; then
      echo "Error: $TARGET_FILE does not exist" >&2
      exit 1
    fi

    # The pin lives in two places in this file: the revision is the `aiTestsRev`
    # let-binding (`rev = aiTestsRev` inside fetchgit) and the hash is the `hash`
    # line of the `aiTests` block, which may still read `pkgs.lib.fakeHash` until
    # someone computes it. Both are read from there so the command stays correct
    # if the file gains other fetchgit calls.
    read_rev() {
      sed -n 's/^ *aiTestsRev = "\([^"]*\)".*/\1/p' "$TARGET_FILE" | head -n 1
    }
    read_hash() {
      sed -n '/aiTests = pkgs.fetchgit/,/};/s/^ *hash = "\([^"]*\)".*/\1/p' "$TARGET_FILE" | head -n 1
    }
    CURRENT_REV=$(read_rev)
    OLD_HASH=$(read_hash)
    [ -z "$OLD_HASH" ] && OLD_HASH="(uncomputed)"
    if [ -z "$CURRENT_REV" ]; then
      echo "Error: the aiTests pin of $TARGET_FILE has no aiTestsRev" >&2
      exit 1
    fi

    echo "Reading the HEAD of $BRANCH at $REPO_URL..."
    if ! REMOTE=$(git ls-remote "$REPO_URL" "refs/heads/$BRANCH" 2>&1); then
      # A network failure does not justify blocking anything: the committed pin is
      # valid and reproducible, so the pin is left untouched.
      echo "Warning: could not read the remote ($REMOTE). Keeping $CURRENT_REV." >&2
      exit 0
    fi
    NEW_REV=$(printf '%s\n' "$REMOTE" | awk 'NR == 1 {print $1}')
    if [ -z "$NEW_REV" ]; then
      echo "Warning: the remote returned no rev for $BRANCH. Keeping $CURRENT_REV." >&2
      exit 0
    fi

    if [ "$NEW_REV" = "$CURRENT_REV" ]; then
      echo "ai-tests is already at $CURRENT_REV; nothing to update."
      exit 0
    fi

    echo "Current pin: $CURRENT_REV"
    echo "New pin:     $NEW_REV"
    echo "Computing the checkout hash..."

    if ! PREFETCH=$(nix-prefetch-git --url "$REPO_URL" --rev "$NEW_REV" --quiet 2>&1); then
      echo "Error: nix-prefetch-git failed; the pin is left untouched." >&2
      printf '%s\n' "$PREFETCH" >&2
      exit 1
    fi
    NEW_HASH=$(printf '%s\n' "$PREFETCH" | jq -r '.hash // empty')
    if [ -z "$NEW_HASH" ]; then
      echo "Error: nix-prefetch-git returned no usable hash; the pin is left untouched." >&2
      printf '%s\n' "$PREFETCH" >&2
      exit 1
    fi

    # The revision literal appears once, in the aiTestsRev binding; the hash line is
    # rewritten whatever it held (a quoted SRI or pkgs.lib.fakeHash), scoped to the
    # aiTests block so nothing else is touched.
    sed -i \
      -e "s|aiTestsRev = \"[^\"]*\"|aiTestsRev = \"$NEW_REV\"|" \
      -e "/aiTests = pkgs.fetchgit/,/};/s|^ *hash = .*;|    hash = \"$NEW_HASH\";|" \
      "$TARGET_FILE"

    if [ "$(read_rev)" != "$NEW_REV" ] || [ "$(read_hash)" != "$NEW_HASH" ]; then
      echo "Error: the substitution was not written to $TARGET_FILE" >&2
      exit 1
    fi

    echo "Updated ai-tests"
    echo "  rev:  $CURRENT_REV -> $NEW_REV"
    echo "  hash: $OLD_HASH -> $NEW_HASH"
    echo "The change is not committed. ai-tests-harness also carries a pnpmDeps hash"
    echo "(pkgs.lib.fakeHash until built once); recompute it on a machine with nix."
    echo "The pinned commits must be pushed to GitLab before fetchgit can see them."
  '';
}
