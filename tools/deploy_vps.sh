#!/usr/bin/env bash
# Export the game and push it plus the lobby manager to the VPS, then publish the web build over FTP.
# Thin wrapper around server/deploy_vps.sh and tools/deploy_web.sh.
#
#   tools/deploy_vps.sh            VPS (restart the manager only if no game is running) + web build
#   tools/deploy_vps.sh --force    restart the manager even if players are connected (kicks them)
#   tools/deploy_vps.sh --no-web   VPS only
#   tools/deploy_vps.sh --web-only web build only (https://terrageneratingstation.interatom.online/)
#
# Regenerates the annunciator table first so the server's copy matches scene.tscn.
set -euo pipefail
cd "$(dirname "$0")/.."

VPS=1; WEB=1; PASS=()
for a in "$@"; do
  case "$a" in
    --no-web)   WEB=0 ;;
    --web-only) VPS=0 ;;
    *)          PASS+=("$a") ;;
  esac
done

tools/gen_annunciators.sh

if [ "$VPS" = 1 ]; then
  # server/deploy_vps.sh calls plain `godot`; fall back to godot-4.7.2 if that is all there is
  if ! command -v godot >/dev/null; then
    shim="$(mktemp -d)"; trap 'rm -rf "$shim"' EXIT
    ln -s "$(command -v godot-4.7.2)" "$shim/godot"; PATH="$shim:$PATH"
  fi
  server/deploy_vps.sh "${PASS[@]}"
fi

if [ "$WEB" = 1 ]; then
  tools/deploy_web.sh
fi
