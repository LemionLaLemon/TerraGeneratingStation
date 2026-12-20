extends Node3D

signal pressed
signal released

@onready var collideArea = $StaticBody3D
@onready var sound = $Sound
@onready var solid = $Top
@onready var normalSolidHeight = solid.position.y
@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var tween
var held: bool = false

# A press is sent to the plant host, which relays it to the other players (Plant._rpcBtn) so they hear the click and see
# the cap go in. Our own press marks `down` first, so it is never replayed back at us.
var down: bool = false
var downShown: bool = false
var remoteSound: AudioStreamPlayer3D
var _tag := ""

func _ready():
	_tag = (equipmentTag if equipmentTag != "" else "ann:" + str(get_path())) + ".btn" # the scene path is identical on every client
	Plant.registry[_tag] = self
	sound.max_polyphony = 4
	remoteSound = sound.duplicate()
	remoteSound.name = "RemoteSound"
	add_child(remoteSound)
	collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	collideArea.input_ray_pickable = true
	collideArea.input_event.connect(_on_input_event)

func _process(_dt):
	if down != downShown:
		downShown = down
		_press(0.0025 if down else 0.0)
		if down:
			remoteSound.play()

func _press(dx):
	if tween:
		tween.kill()
	tween = create_tween().set_parallel(true)
	tween.tween_property(solid, "position:y", normalSolidHeight - dx, 0.06)

func _on_input_event(_camera, event, _pos, _normal, _shape_idx):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = true
		sound.play()
		_press(0.0025)
		down = true
		downShown = true
		Plant.command(_tag, "down", [true])
		pressed.emit()

func _input(event):
	if held and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = false
		_press(0.0)
		down = false
		downShown = false
		Plant.command(_tag, "down", [false])
		released.emit()
