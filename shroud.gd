extends Node3D

@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var open: bool = false
var closeAngle: float = 0.0
var openAngle: float = -126.0
var swingSpeed: float = 600.0 # deg/s

func _ready() -> void:
	var body = $Cover/StaticBody3D
	body.input_event.connect(_on_cover_input)
	body.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	body.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))

func _on_cover_input(_camera, event, _pos, _normal, _shape):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		open = not open

func _process(delta: float) -> void:
	var target = openAngle if open else closeAngle
	$Cover.rotation_degrees.x = move_toward($Cover.rotation_degrees.x, target, swingSpeed * delta)
