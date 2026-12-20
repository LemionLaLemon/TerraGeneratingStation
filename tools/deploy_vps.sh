#!/usr/bin/env bash
# Export the game and push it plus the lobby manager to the VPS. Thin wrapper around server/deploy_vps.sh.
#
#   tools/deploy_vps.sh            deploy; restart the manager only if no game is running
#   tools/deploy_vps.sh --force    restart even if players are connected (kicks them)
#
# Regenerates the annunciator table first so the server's copy matches scene.tscn.
set -euo pipefail
cd "$(dirname "$0")/.."

tools/gen_annunciators.sh
# server/deploy_vps.sh calls plain `godot`; fall back to godot-4.7.2 if that is all there is
if ! command -v godot >/dev/null; then
  shim="$(mktemp -d)"; trap 'rm -rf "$shim"' EXIT
  ln -s "$(command -v godot-4.7.2)" "$shim/godot"; PATH="$shim:$PATH"
fi
exec server/deploy_vps.sh "$@"
