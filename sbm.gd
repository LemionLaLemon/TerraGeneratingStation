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
		swing = not breaker.closed
		Plant.command(breakerName, "closed", [not breaker.closed])
		Plant.command(breakerName, "pressDir", [-1 if swing else 1])
		
func _setColor():
	FixPerformance.shared_material(flag, 0, _flagBase, {"albedo_color": Color("FF0000") if closed else Color("00FF00")})

func _input(event):
	if held and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = false
		Plant.command(breakerName, "pressDir", [0])

func _process(_dt):
	if breaker == null:
		return
	if breaker.pressDir != lastDir:
		lastDir = breaker.pressDir
		_press()
	if breaker.closed != closed:
		closed = breaker.closed
		_setColor()
		sound.play()
