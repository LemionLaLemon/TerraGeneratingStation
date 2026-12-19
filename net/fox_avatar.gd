extends Node3D
# Other players, as the fox sprite (imported/*-sheet.webp, split by tools/split_fox_head.py).
#
# A flat side-view sprite is invisible when seen end-on, so the sprite's plane is kept at most
# MAX_EDGE_DEG away from facing the viewer: it still points the way the player faces, but yaws
# toward whoever is looking just far enough that it never turns into a thin sheet.
# The head is its own sprite on a neck pivot and tilts with the player's look pitch.

const HEIGHT := 1.1 # metres, head top to feet (the player capsule is 1.6 m)
const FLOOR_Y := -0.8 # bottom of the player capsule, relative to the player origin
const MAX_EDGE_DEG := 40.0 # 0 = always face the viewer (full billboard), 90 = never turn toward them
const HEAD_PITCH_SCALE := 1.0 # the sender already aims the head at what its player looks at (see Net._pose_tick)
const HEAD_PITCH_MIN := -0.4 # rad, looking down: past this the chin sinks into the poncho
const HEAD_PITCH_MAX := 0.25 # rad, looking up: past this the head lifts off the collar
const MOVING_MPS := 0.4

# Sheet data: grid, frame count, fps, neck pivot (px inside a frame), x (px) of the front foot, which sits at the player origin
const SHEETS := {
	"walk": {"cols": 4, "rows": 3, "n": 12, "fps": 14.0, "neck": Vector2(400, 300), "cx": 420.0,
		"body": "res://imported/fox-walk-nohead.png", "head": "res://imported/fox-walk-head.png",
		"clothes": "res://imported/walk-clothes-sheet.webp", "size": Vector2(2882, 1620)},
	"idle": {"cols": 3, "rows": 2, "n": 5, "fps": 6.0, "neck": Vector2(390, 300), "cx": 434.0,
		"body": "res://imported/fox-idle-nohead.png", "head": "res://imported/fox-idle-head.png",
		"clothes": "res://imported/idle-clothes-sheet.webp", "size": Vector2(2162, 1080)},
}
const CONTENT_H_PX := 370.0 # head top to feet inside a 540 px frame (feet are on the frame's bottom edge)
const FRAME_H_PX := 540.0
# Height of the head's neck pivot above the player origin (the fox is much lower than the camera).
const NECK_Y := FLOOR_Y + (FRAME_H_PX - 300.0) * HEIGHT / CONTENT_H_PX

var _face: Node3D
var _rig: Node3D
var _neck: Node3D
var _body: Sprite3D
var _clothes: Sprite3D
var _head: Sprite3D
var _sheet := ""
var _t := 0.0
var _last := Vector3.ZERO
var _speed := 0.0
var _pitch := 0.0

func _ready() -> void:
	_face = Node3D.new()
	_face.rotation.y = PI / 2.0 # sprite's +X (fox faces right in the art) -> avatar forward (-Z)
	add_child(_face)
	_rig = Node3D.new()
	_face.add_child(_rig)
	_neck = Node3D.new()
	_rig.add_child(_neck) # pivot, positioned per sheet
	_body = _layer(_rig, 0)
	_clothes = _layer(_rig, 1)
	_head = _layer(_neck, 2)
	_last = global_position
	_apply_sheet("idle")

func _layer(parent: Node3D, prio: int) -> Sprite3D:
	var s := Sprite3D.new()
	s.shaded = false
	s.double_sided = true
	s.transparent = true
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.render_priority = prio
	s.pixel_size = HEIGHT / CONTENT_H_PX
	parent.add_child(s)
	return s

func _apply_sheet(name: String) -> void:
	_sheet = name
	var d: Dictionary = SHEETS[name]
	var ps := HEIGHT / CONTENT_H_PX
	var fsz := Vector2((d.size as Vector2).x / d.cols, (d.size as Vector2).y / d.rows)
	for s: Sprite3D in [_body, _clothes, _head]:
		s.hframes = d.cols
		s.vframes = d.rows
	_body.texture = load(d.body)
	_clothes.texture = load(d.clothes)
	_head.texture = load(d.head)
	# Rig origin = frame centre. Feet (frame bottom) on the floor, front foot under the player origin.
	_rig.position = Vector3(-(d.cx - fsz.x / 2.0) * ps, FLOOR_Y + (FRAME_H_PX / 2.0) * ps, 0.0)
	# Head: pivot at the neck, sprite offset so the frame still lines up with the body.
	var neck: Vector2 = d.neck
	var p := Vector2(neck.x - fsz.x / 2.0, fsz.y / 2.0 - neck.y) # neck in centred, y-up pixels
	_neck.position = Vector3(p.x * ps, p.y * ps, 0.0)
	_head.offset = -p
	_t = 0.0

func set_pitch(pitch: float) -> void:
	_pitch = pitch

func _process(dt: float) -> void:
	if dt <= 0.0:
		return
	var moved := global_position - _last
	moved.y = 0.0
	_last = global_position
	_speed = lerpf(_speed, moved.length() / dt, clampf(dt * 8.0, 0.0, 1.0))
	var want := "walk" if _speed > MOVING_MPS else "idle"
	if want != _sheet:
		_apply_sheet(want)
	var d: Dictionary = SHEETS[_sheet]
	_t += dt * d.fps
	var f := int(_t) % int(d.n)
	_body.frame = f
	_clothes.frame = f
	_head.frame = f
	_neck.rotation.z = clampf(_pitch * HEAD_PITCH_SCALE, HEAD_PITCH_MIN, HEAD_PITCH_MAX)
	_face_viewer(dt)

func _face_viewer(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var v := global_position - cam.global_position
	v.y = 0.0
	if v.length() < 0.01:
		return
	var view_a := atan2(v.x, v.z)
	# the sprite's plane normal, in world yaw terms (ignoring our own correction)
	var normal_a := rotation.y + PI / 2.0
	# angle between the view direction and the plane normal, folded to -90..90 (the sheet is two-sided)
	var diff := wrapf(view_a - normal_a + PI / 2.0, 0.0, PI) - PI / 2.0
	var over := absf(diff) - deg_to_rad(MAX_EDGE_DEG)
	var corr := signf(diff) * over if over > 0.0 else 0.0
	_face.rotation.y = lerp_angle(_face.rotation.y, PI / 2.0 + corr, clampf(dt * 10.0, 0.0, 1.0))
