# THIS IS A MOMENTARY PUSHBUTTON!!!!
# これは TOGGLED BUTTON　じゃないよ！ USE THE SQUARE ONE FOR THAT ばか
@tool
extends Node3D

signal pressed
signal released

@export var breakerName: String = ""
@export var signalName: String = ""
@export var buttonColor: Color = "#2c2c2c":
	set(v):
		buttonColor = v
		if is_node_ready():
			_topMaterial().albedo_color = v
@export var pressTrip: bool = false
@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var breaker
var fireSignal
@onready var collideArea = $StaticBody3D
@onready var sound = $Sound
@onready var solid = $Top
@onready var normalSolidHeight = solid.position.y
var tween
var held: bool = false
var topMaterial

# I guess we be replicating these directly to plant...
var down: bool = false
var downShown: bool = false

func _topMaterial():
	if topMaterial == null:
		var src = $Top.get_surface_override_material(0)
		if src == null:
			src = $Top.get_active_material(0)
		topMaterial = src.duplicate()
		$Top.set_surface_override_material(0, topMaterial)
	return topMaterial

func _ready():
	_setup_sounds()
	_topMaterial().albedo_color = buttonColor
	
	if not Engine.is_editor_hint():
		Plant.registry[equipmentTag + ".btn"] = self
		collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
		collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
		collideArea.input_ray_pickable = true
		collideArea.input_event.connect(_on_input_event)
		breaker = Plant.get(breakerName)
		if breaker == null:
			push_error("Breaker na kaput")
		
		fireSignal = Plant.has_signal(signalName)

var _pending: int = 0 # own clicks whose echo (the replicated press) has not come back yet
var _pendingUntil: int = 0
var remoteSound: AudioStreamPlayer3D

# Two sources: `sound` is for this player's own clicks, played the instant they happen (spam-able, overlaps).
# `remoteSound` is for presses that arrive from other players. Our own click is echoed back by the plant however
# late; each local click remembers one echo is coming and swallows the first matching change, so it is never heard twice.
func _setup_sounds():
	sound.max_polyphony = 4
	remoteSound = sound.duplicate()
	remoteSound.name = "RemoteSound"
	add_child(remoteSound)

func _click_sound():
	if multiplayer.is_server(): # only the plant's host sees its own press come back; a client is never echoed (the relay skips the sender)
		_pending += 1
		_pendingUntil = Time.get_ticks_msec() + 3000 # a click the plant rejects never echoes, don't wait forever
	sound.play()

func _remote_sound():
	if _pending > 0 and Time.get_ticks_msec() < _pendingUntil:
		_pending -= 1
		return
	_pending = 0
	remoteSound.play()

func _process(_dt):
	if Engine.is_editor_hint():
		return
	if down != downShown:
		downShown = down
		_press(0.0025 if down else 0.0)
		if down:
			_remote_sound()

func _press(dx):
	if tween:
		tween.kill()
	tween = create_tween().set_parallel(true)
	tween.tween_property(solid, "position:y", normalSolidHeight - dx, 0.06)

func _on_input_event(_camera, event, _pos, _normal, _shape_idx):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = true
		_click_sound()
		Plant.command(equipmentTag + ".btn", "down", [true])
		if breaker and not pressTrip:
			Plant.command(breakerName, "close")
		if breaker and pressTrip:
			Plant.command(breakerName, "open")
		if fireSignal:
			Plant.command(signalName, "emit")
		pressed.emit()

func _input(event):
	if held and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = false
		Plant.command(equipmentTag + ".btn", "down", [false])
		released.emit()
