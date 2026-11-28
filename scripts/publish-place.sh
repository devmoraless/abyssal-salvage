#!/usr/bin/env bash
# Built by uak deploy · publish this Rojo project to a Roblox place with Open Cloud. A HUMAN runs it, never an agent.
#   bash scripts/publish-place.sh            build and publish to the TEST place (ROBLOX_TEST_PLACE_ID)
#   bash scripts/publish-place.sh --live     build and publish to the LIVE place (ROBLOX_LIVE_PLACE_ID); asks to confirm
#   bash scripts/publish-place.sh --save     upload as a saved, unpublished version
# Needs: rojo, curl; ROBLOX_API_KEY (universe:publish, user-owned key) and the place IDs in the environment.
# API: create.roblox.com/docs/cloud/guides/usage-place-publishing (PATCH assets/v1/assets/{placeId}, then poll the operation).
set -eu
live=no published=true
for a in "$@"; do case "$a" in --live) live=yes;; --save) published=false;; *) echo "Usage: $0 [--live] [--save]" >&2; exit 2;; esac; done
if [ -n "${UAK_AGENT:-}" ] || { [ -f .uak-env ] && grep -q '^UAK_AGENT=' .uak-env && [ -z "${UAK_HUMAN:-}" ]; }; then
  echo "publish-place: publishing is a human step (AGENTS.md 1.3). A human runs it with UAK_HUMAN=<name>." >&2; exit 3
fi
: "${ROBLOX_API_KEY:?set ROBLOX_API_KEY (never commit it)}"
if [ "$live" = yes ]; then place=${ROBLOX_LIVE_PLACE_ID:?set ROBLOX_LIVE_PLACE_ID}
  printf 'Publish to the LIVE place %s? Players will get this build. Type the place ID to confirm: ' "$place"
  read -r answer; [ "$answer" = "$place" ] || { echo "publish-place: not confirmed, nothing sent." >&2; exit 1; }
else place=${ROBLOX_TEST_PLACE_ID:?set ROBLOX_TEST_PLACE_ID}; fi
mkdir -p build
rojo build -o build/game.rbxl
resp=$(curl -sS --fail-with-body -X PATCH "https://apis.roblox.com/assets/v1/assets/$place" \
  -H "x-api-key: $ROBLOX_API_KEY" \
  --form-string "request={\"assetId\": $place, \"assetType\": \"Place\", \"published\": $published}" \
  -F "fileContent=@build/game.rbxl;type=application/octet-stream")
op=$(printf '%s' "$resp" | sed -n 's/.*"path"[[:space:]]*:[[:space:]]*"\(operations\/[^"]*\)".*/\1/p')
[ -n "$op" ] || { echo "publish-place: unexpected answer: $resp" >&2; exit 1; }
for _ in $(seq 1 60); do
  st=$(curl -sS -H "x-api-key: $ROBLOX_API_KEY" "https://apis.roblox.com/assets/v1/$op")
  case "$st" in *'"done": true'*|*'"done":true'*)
    case "$st" in *'"error"'*) echo "publish-place: failed: $st" >&2; exit 1;; esac
    rev=$(printf '%s' "$st" | sed -n 's/.*"revisionId"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    echo "PUBLISHED place $place revision ${rev:-?} (published=$published). Check it on a phone before telling anyone."; exit 0;;
  esac
  sleep 2
done
echo "publish-place: still processing after 2 min: $op" >&2; exit 1
