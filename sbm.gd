extends Node3D

@export var breakerName: String = ""
@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var breaker: Breaker
var closed: bool = false
@onready var collideArea = $StaticBody3D
@onready var sound = $Sound
@onready var handle = $Handle
@onready var flag = $Flag
var HandleNormalAngle = 0
var HandleOperationAngle = 45
var tween
var held: bool = false
var swing: bool
var lastDir: int = 0
var _flagBase: Material

func _press():
	if tween:
		tween.kill()
	var target = HandleNormalAngle
	if breaker.pressDir == 1:
		target = HandleOperationAngle
	elif breaker.pressDir == -1:
		target = -HandleOperationAngle
	tween = create_tween()
	tween.tween_property(handle, "rotation_degrees:y", target, 0.05)

func _ready():
	_setup_sounds()
	_flagBase = flag.get_active_material(0)
	breaker = Plant.get(breakerName)
	collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	if breaker == null:
		push_error("Breaker na kaput")
		return
		
	closed = breaker.isClosed()
	collideArea.input_ray_pickable = true
	collideArea.input_event.connect(_on_input_event)
	_setColor()

func _on_input_event(_camera, event, _pos, _normal, _shape_idx):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = true
		_click_sound()
		swing = not breaker.closed
		Plant.command(breakerName, "closed", [not breaker.closed])
		Plant.command(breakerName, "pressDir", [-1 if swing else 1])
		
func _setColor():
	FixPerformance.shared_material(flag, 0, _flagBase, {"albedo_color": Color("FF0000") if closed else Color("00FF00")})

func _input(event):
	if held and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = false
		Plant.command(breakerName, "pressDir", [0])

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
	if breaker == null:
		return
	if breaker.pressDir != lastDir:
		lastDir = breaker.pressDir
		_press()
		if lastDir != 0:
			_remote_sound() # remote players: pressDir replicates even when the plant resets closed within a tick
	if breaker.closed != closed:
		closed = breaker.closed
		_setColor()
