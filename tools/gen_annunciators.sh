#!/usr/bin/env bash
# Regenerates Plant/annunciator_data.gd from the tiles placed in scene.tscn.
# Run after adding, moving, renaming or re-wording an annunciator tile (the server-side plant reads this table).
#
#   tools/gen_annunciators.sh               (uses GODOT=/path/to/godot, else godot, else godot-4.7.2)
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$(command -v godot || command -v godot-4.7.2 || true)}"
[ -n "$GODOT" ] || { echo "godot not found: set GODOT=/path/to/godot" >&2; exit 1; }

"$GODOT" --headless --path . -s tools/gen_annunciators.gd
