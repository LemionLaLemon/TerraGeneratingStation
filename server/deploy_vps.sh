#!/usr/bin/env bash
# Export the game for Linux and push it + the lobby manager to the VPS, then (re)start the manager.
#
#   server/deploy_vps.sh            deploy; restart the manager only if no game is running
#   server/deploy_vps.sh --force    restart even if players are connected (kicks them)
#
# Needs: `godot` (4.7, Linux export template installed) and `ssh vps` keyed. No sudo anywhere.
# Before the FIRST deploy read the board (`board show`) and register the ports; see the docs.
set -euo pipefail

HOST=${TERRA_VPS:-vps}
DIR=${TERRA_VPS_DIR:-terra-mp}
PUBLIC_HOST=${TERRA_PUBLIC_HOST:-76.13.212.188}
FORCE=${1:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "== exporting (Linux release) =="
godot --headless --path "$ROOT" --export-release "Linux" "$TMP/TerraGeneratingStation.x86_64" >"$TMP/export.log" 2>&1 \
  || { tail -20 "$TMP/export.log"; echo "export failed"; exit 1; }
[ -s "$TMP/TerraGeneratingStation.x86_64" ] || { echo "export produced no binary"; exit 1; }

echo "== uploading to $HOST:~/$DIR =="
ssh -o BatchMode=yes "$HOST" "mkdir -p ~/$DIR/logs"
scp -q "$TMP/TerraGeneratingStation.x86_64" "$HOST:$DIR/TerraGeneratingStation.x86_64.new"
scp -q "$ROOT/server/terra_lobby.py" "$HOST:$DIR/terra_lobby.py.new"
# rename over the old files: running servers keep their old inode, so this never hits "text file busy"
ssh -o BatchMode=yes "$HOST" "cd ~/$DIR && chmod +x *.new && mv -f TerraGeneratingStation.x86_64.new TerraGeneratingStation.x86_64 && mv -f terra_lobby.py.new terra_lobby.py"

echo "== (re)starting manager =="
ssh -o BatchMode=yes "$HOST" bash -s -- "$DIR" "$PUBLIC_HOST" "$FORCE" <<'EOS'
set -e
DIR=$1; PUBLIC=$2; FORCE=$3
cd ~/$DIR
if pm2 describe terra-lobby >/dev/null 2>&1; then
  BUSY=$(python3 terra_lobby.py status 2>/dev/null | grep -c " udp/" || true)
  if [ "$BUSY" != "0" ] && [ "$FORCE" != "--force" ]; then
    echo "$BUSY game(s) running: files updated, manager NOT restarted (new code applies on next restart; use --force)"
    exit 0
  fi
  pm2 restart terra-lobby >/dev/null
else
  pm2 start terra_lobby.py --name terra-lobby --interpreter python3 -- serve \
    --public-host "$PUBLIC" --http-bind 127.0.0.1 --server-bin "$HOME/$DIR/TerraGeneratingStation.x86_64" --log-dir "$HOME/$DIR/logs" >/dev/null
fi
pm2 save >/dev/null
sleep 2
curl -s -m 4 localhost:7770/health && echo
EOS
echo "== done =="
