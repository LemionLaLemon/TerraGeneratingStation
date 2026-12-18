#!/usr/bin/env bash
# Rebuilds occluders/plant_shell.occ: the occlusion-culling shape the scene's PlantOccluder node uses.
# It is made from the building's big solid pieces (walls, floors, ceilings, the reactor hall shell), so
# the renderer can skip everything hidden behind them. Run after changing the building model.
#
#   tools/build_occluder.sh                 (uses `godot` from PATH, or GODOT=/path/to/godot)
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
OUT="res://occluders/plant_shell.occ"
MIN_SIZE=12.0   # metres: only the big shell pieces
MAX_TRIS=400    # simple slabs and boxes only

script="$(mktemp --suffix=.gd)"
trap 'rm -f "$script"' EXIT

cat > "$script" <<GD
extends SceneTree

func _initialize() -> void:
	await process_frame
	var game: Node = load("res://scene.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var plant: Node3D = game.get_node("plant")
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var used := 0
	for m in plant.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or mi.get_parent() != plant:
			continue
		var a: AABB = mi.global_transform * mi.get_aabb()
		if maxf(a.size.x, maxf(a.size.y, a.size.z)) < $MIN_SIZE:
			continue
		var tris := 0
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var ix = arr[Mesh.ARRAY_INDEX]
			tris += (ix.size() if ix != null and ix.size() > 0 else arr[Mesh.ARRAY_VERTEX].size()) / 3
		if tris > $MAX_TRIS:
			continue
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			var base := verts.size()
			for p in v:
				verts.append(mi.global_transform * p) # the occluder sits at the origin: world space
			if ix != null and ix.size() > 0:
				for i in ix:
					idx.append(base + i)
			else:
				for i in v.size():
					idx.append(base + i)
		used += 1
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, idx)
	ResourceSaver.save(occ, "$OUT")
	print("occluder: %d meshes, %d triangles -> $OUT" % [used, idx.size() / 3])
	quit(0)
GD

"$GODOT" --headless --path . -s "$script" 2>&1 | grep -E "^occluder|SCRIPT ERROR|Parse Error" || { echo "build failed" >&2; exit 1; }
