#!/usr/bin/env bash
# Deploy the committed HEAD to a Sprites 1 sprite and restart its web service.
# Usage: scripts/deploy-sprite.sh [sprite-name]   (default: lyreboard-smoke)
# Builds on the sprite (its Elixir/OTP differ from local). Uncommitted changes
# are NOT deployed (git archive). The sprite's ~/lyreboard-run.sh holds env.
set -euo pipefail
SPRITE="${1:-lyreboard-smoke}"
FLY="command fly"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

[[ -z "$(git status --porcelain --untracked-files=no)" ]] || echo "⚠ uncommitted changes will not be deployed"
REV=$(git rev-parse --short HEAD)
echo "→ packaging $REV"
git archive --format=tar.gz -o "$TMP/lyreboard.tgz" HEAD
$FLY sprites file push "$TMP/lyreboard.tgz" "$SPRITE:/home/sprite/lyreboard.tgz" >/dev/null

echo "→ building on $SPRITE"
$FLY sprites exec -s "$SPRITE" --timeout 900s -- sh -lc "
  set -e
  rm -rf ~/lyreboard-next && mkdir ~/lyreboard-next && tar -xzf ~/lyreboard.tgz -C ~/lyreboard-next
  cd ~/lyreboard-next
  export MIX_ENV=prod
  (cd assets && npm ci --omit=dev --no-audit --no-fund 2>&1 | grep -v '^npm \(warn\|notice\)' || true)
  mix deps.get --only prod >/dev/null
  mix compile >/dev/null 2>&1  # generates phoenix-colocated hooks that app.js imports
  # Reuse the previous build's tailwind/esbuild binaries (same versions are
  # skipped by assets.setup): downloading them from GitHub with Erlang's
  # HTTP client can fail on TLS ('bad_cert, max_path_length_reached').
  mkdir -p _build && cp ~/lyreboard-src/_build/tailwind-* ~/lyreboard-src/_build/esbuild-* _build/ 2>/dev/null || true
  mix assets.setup >/dev/null
  mix assets.deploy >/dev/null
  mix release --overwrite >/dev/null
  echo $REV > REVISION
  rm -rf ~/lyreboard-prev && { [ -d ~/lyreboard-src ] && mv ~/lyreboard-src ~/lyreboard-prev || true; }
  mv ~/lyreboard-next ~/lyreboard-src
  sprite-env services restart web >/dev/null
  sleep 6
  curl -s -o /dev/null -w 'local http %{http_code}\n' http://localhost:8080/
" 2>&1 | grep -v "automatically selected"
echo "✓ $SPRITE now runs $REV  ($($FLY sprites url -s "$SPRITE" 2>/dev/null | tail -1))"
