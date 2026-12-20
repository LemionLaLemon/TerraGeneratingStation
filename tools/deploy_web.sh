#!/usr/bin/env bash
# Export the web build and publish it over FTP to https://terrageneratingstation.interatom.online/
#
#   tools/deploy_web.sh              export + upload
#   tools/deploy_web.sh --no-upload  export only (the build is left in $BUILD/web for a local test)
#   tools/deploy_web.sh --dry-run    export, then only list what the upload would do
#
# Follows the Hermes skill godot-web-export-publish: the export is done from a COPY of the project (never from the repo),
# with a Web preset added to the copy only, no threads (so a plain static host works without COOP/COEP headers).
# The copy lives in $BUILD and is kept between runs, so the Godot import cache makes later exports fast.
# The web build is single-player: multiplayer uses ENet (UDP), which browsers cannot open.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${TERRA_WEB_BUILD:-$HOME/.cache/terra-web-build}
REMOTE=${TERRA_WEB_REMOTE:-terrageneratingstation}
URL=https://terrageneratingstation.interatom.online
MODE=${1:-}
GODOT=$(command -v godot || command -v godot-4.7.2) || { echo "no godot on PATH"; exit 1; }

TEMPLATES="$HOME/.local/share/godot/export_templates/$("$GODOT" --version | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+)\.([a-z]+).*/\1.\2/')"
[ -f "$TEMPLATES/web_nothreads_release.zip" ] || { echo "missing web export templates in $TEMPLATES"; exit 1; }

echo "== copying the project to $BUILD =="
mkdir -p "$BUILD"
rsync -a --delete --exclude=.git --exclude=dist --exclude=takes --exclude=web --exclude=export_presets.cfg "$ROOT"/ "$BUILD"/
cp "$ROOT/export_presets.cfg" "$BUILD/export_presets.cfg"

# append a Web preset to the copy (presets must be numbered one after another, no gaps)
if ! grep -q 'platform="Web"' "$BUILD/export_presets.cfg"; then
  N=$(grep -c '^\[preset\.[0-9]*\]$' "$BUILD/export_presets.cfg")
  cat >> "$BUILD/export_presets.cfg" <<PRESET

[preset.$N]

name="Web"
platform="Web"
runnable=true
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="addons/pdfium-gde/*, addons/pdf_prerender/*"
export_path="web/index.html"
encrypt_pck=false
encrypt_directory=false

[preset.$N.options]

custom_template/debug=""
custom_template/release=""
variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=false
html/export_icon=true
html/custom_html_shell=""
html/head_include=""
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
html/experimental_virtual_keyboard=false
progressive_web_app/enabled=false
PRESET
fi

echo "== exporting (Web, no threads) =="
rm -rf "$BUILD/web"; mkdir -p "$BUILD/web"
"$GODOT" --headless --path "$BUILD" --export-release "Web" web/index.html >"$BUILD/export.log" 2>&1 || true
for f in index.html index.js index.wasm index.pck; do
  [ -s "$BUILD/web/$f" ] || { tail -25 "$BUILD/export.log"; echo "export failed: web/$f is missing"; exit 1; }
done
du -sh "$BUILD/web" | awk '{print "export ok, " $1}'

case "$MODE" in
  --no-upload) echo "not uploading. Test it with: (cd $BUILD/web && python3 -m http.server 8000)"; exit 0 ;;
  --dry-run)   python3 "$ROOT/tools/ftp_upload.py" "$BUILD/web" "$REMOTE" --dry-run; exit 0 ;;
esac

echo "== uploading over FTP =="
python3 "$ROOT/tools/ftp_upload.py" "$BUILD/web" "$REMOTE"
echo "== done: $URL (the first load is slow, the wasm and pck are large) =="
