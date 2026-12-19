extends Node3D

@export var breakerName: String = ""
@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var breaker: MotorOperatedValve
var closed: bool = false
@onready var collideArea = $StaticBody3D
@onready var sound = $Sound
@onready var handle = $Handle
# Handle angle (rotation_degrees.y). The painted arrow points at 0 = away from the lamps, -90 = toward them, and each
# state sits 45 deg to one side of that, aimed at its own lamp: closed -> green lamp, open -> red lamp.
var closedPosition = -135
var openPosition = -45
var tween

func _press():
	if tween:
		tween.kill()
	tween = create_tween()
	var target = closedPosition if closed else openPosition
	tween.tween_property(handle, "rotation_degrees:y", target, 0.05)

func _ready():
	breaker = Plant.get(breakerName)
	collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	if breaker == null and not Engine.is_editor_hint():
		push_error("Breaker na kaput")
		return
		
	closed = breaker.isClosed()
	handle.rotation_degrees.y = closedPosition if closed else openPosition
	collideArea.input_ray_pickable = true
	collideArea.input_event.connect(_on_input_event)

func _on_input_event(_camera, event, _pos, _normal, _shape_idx):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		sound.play()
		Plant.command(breakerName, "open" if closed else "close")

func _process(_dt):
	if breaker != null and breaker.isClosed() != closed:
		closed = breaker.isClosed()
		_press()
