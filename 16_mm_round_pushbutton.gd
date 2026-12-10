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

func _topMaterial():
	if topMaterial == null:
		var src = $Top.get_surface_override_material(0)
		if src == null:
			src = $Top.get_active_material(0)
		topMaterial = src.duplicate()
		$Top.set_surface_override_material(0, topMaterial)
	return topMaterial

func _ready():
	_topMaterial().albedo_color = buttonColor
	collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	collideArea.input_ray_pickable = true
	collideArea.input_event.connect(_on_input_event)
	breaker = Plant.get(breakerName)
	if breaker == null:
		push_error("Breaker na kaput")
	
	fireSignal = Plant.get(signalName)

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
		if breaker and not pressTrip:
			breaker.close()
		if breaker and pressTrip:
			breaker.open()
		pressed.emit()
		if fireSignal:
			fireSignal.emit()

func _input(event):
	if held and event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		held = false
		_press(0.0)
		released.emit()
