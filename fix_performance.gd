@tool
class_name FixPerformance
extends RefCounted
# Every performance fix for the control room, in one place. Other scripts call into this file:
#
#   1. Screens     FixPerformance.throttle(viewport, host, every)     SubViewports redraw only when needed
#   2. Materials   FixPerformance.shared_material(mesh, i, base, {})  lamps/segments share materials
#   3. In-core cam FixPerformance.incore_camera(viewport)             camera draws only the tokamak
#   4. Occluder    tools/build_occluder.sh                            rebuilds occluders/plant_shell.occ


# ═══════════════════════════════════════════════════════════════════════════════════════════════
# 1. SCREENS
# A SubViewport left on "update when visible" renders every frame. Throttle switches it to
# UPDATE_DISABLED and re-renders it
#   - every `every` seconds while the screen showing it is in front of the camera (0 = never on its own),
#   - whenever request() is called (the content changed),
#   - once when the screen comes back into view.
# `host` is the Node3D carrying the screen; its meshes give the on-screen bounds.
# ═══════════════════════════════════════════════════════════════════════════════════════════════

class Throttle extends Node:
	var viewport: SubViewport
	var interval: float = 0.0
	var enabled: bool = true # false = leave the viewport fully off (e.g. the plasma graphics setting)
	var _acc: float = 0.0
	var _dirty: bool = true
	var _on_screen: bool = true

	func _ready() -> void:
		if Engine.is_editor_hint() or viewport == null or DisplayServer.get_name() == "headless":
			return
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var host := get_parent() as Node3D
		var box := FixPerformance._local_bounds(host)
		if box.size != Vector3.ZERO:
			var n := VisibleOnScreenNotifier3D.new()
			n.aabb = box.grow(0.05)
			_on_screen = false # the notifier reports on the first frame
			n.screen_entered.connect(func(): _on_screen = true; _dirty = true)
			n.screen_exited.connect(func(): _on_screen = false)
			host.add_child(n)

	func request() -> void:
		_dirty = true

	func _process(dt: float) -> void:
		if viewport == null or not enabled or not _on_screen:
			return
		_acc += dt
		if _dirty or (interval > 0.0 and _acc >= interval):
			_dirty = false
			_acc = 0.0
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

static func throttle(vp: SubViewport, host: Node3D, every: float = 0.0) -> Throttle:
	var t := Throttle.new()
	t.name = "ViewportThrottle"
	t.viewport = vp
	t.interval = every
	host.add_child.call_deferred(t) # the host may still be setting up its children
	return t

# Bounds of `host` and every visual below it, in host space.
static func _local_bounds(host: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := host.global_transform.affine_inverse()
	var visuals: Array = host.find_children("*", "VisualInstance3D", true, false)
	if host is VisualInstance3D:
		visuals.append(host)
	for m in visuals:
		if m is VisibleOnScreenNotifier3D:
			continue
		var a: AABB = inv * (m.global_transform * m.get_aabb())
		out = a if first else out.merge(a)
		first = false
	return out


# ═══════════════════════════════════════════════════════════════════════════════════════════════
# 2. MATERIALS
# Lamps, 7-segment digits and annunciator tiles only ever show a few looks. A private copy of the
# material per node meant ~1000 materials to bind; here every node showing "red, lit" uses the same
# one. `base` is the material the mesh started with (get_active_material() in _ready, before
# anything is applied). Never edit a returned material: ask for another variant.
# ═══════════════════════════════════════════════════════════════════════════════════════════════

static var _materials: Dictionary = {}

static func material_variant(base: Material, props: Dictionary) -> Material:
	var key := str(base.get_instance_id()) + str(props)
	var m: Material = _materials.get(key)
	if m == null:
		m = base.duplicate()
		for p in props:
			m.set(p, props[p])
		_materials[key] = m
	return m

# Sets the surface's override only if it isn't already showing this variant.
static func shared_material(mi: MeshInstance3D, surface: int, base: Material, props: Dictionary) -> void:
	var m := material_variant(base, props)
	if mi.get_surface_override_material(surface) != m:
		mi.set_surface_override_material(surface, m)


# ═══════════════════════════════════════════════════════════════════════════════════════════════
# 3. IN-CORE CAMERA
# The in-core screen is a second render of the world. By default that camera draws everything in
# front of it (control room, building shell, ceiling). Give the tokamak, its cryostat and the
# reflection probe a visual layer of their own and let only this camera see it. A probe is culled
# by the camera mask like any mesh, so without it the view loses its lighting.
# ═══════════════════════════════════════════════════════════════════════════════════════════════

const CAMERA_HZ := 20.0
const CAMERA_LAYER := 2 # visual layer 2
# paths relative to the scene root
const TOKAMAK_NODES := [
	"plant/Tokamak_002-col", "Tokamak",
	"plant/Cube_001", "plant/Cube_002", "plant/Cube_003", # the cryostat port rows
]
const PROBES := ["ReflectionProbe"]

# Call from the in-core SubViewport's _ready(). Returns the throttle so the caller can react to settings.
static func incore_camera(vp: SubViewport) -> Throttle:
	var t := throttle(vp, vp.get_parent(), 1.0 / CAMERA_HZ)
	_incore_setup.call_deferred(vp)
	return t

static func _incore_setup(vp: SubViewport) -> void:
	var cam := vp.find_child("*", true, false) as Camera3D
	var scene_root := vp.owner
	if cam == null or scene_root == null:
		return
	# screen-space AO on a small monitor image is wasted GPU
	var we := vp.get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if we and we.environment:
		var env := we.environment.duplicate() as Environment
		env.ssao_enabled = false
		cam.environment = env
	cam.cull_mask = CAMERA_LAYER
	for path in TOKAMAK_NODES:
		var node := scene_root.get_node_or_null(path)
		if node == null:
			push_warning("in-core camera: %s not found" % path)
			continue
		var visuals: Array = node.find_children("*", "GeometryInstance3D", true, false)
		if node is GeometryInstance3D:
			visuals.append(node)
		for v in visuals:
			v.layers |= CAMERA_LAYER
	for path in PROBES:
		var probe := scene_root.get_node_or_null(path) as VisualInstance3D
		if probe:
			probe.layers |= CAMERA_LAYER
		else:
			push_warning("in-core camera: %s not found" % path)


# ═══════════════════════════════════════════════════════════════════════════════════════════════
# 4. OCCLUDER
# occluders/plant_shell.occ (used by the scene's PlantOccluder node) is built from the building's
# big solid pieces by tools/build_occluder.sh. Re-run that after changing the building model.
# ═══════════════════════════════════════════════════════════════════════════════════════════════
