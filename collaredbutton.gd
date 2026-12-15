extends Node3D

@export var breakerName: String = ""
@export var equipmentTag: String = ""
@export_multiline var description: String = ""
var breaker: Breaker
var closed: bool = false
var armed: bool = false
var armedShown: bool = false
@onready var collideArea = $StaticBody3D
@onready var sound = $Sound
@onready var button = $Button
@onready var normalButtonHeight = button.position.y
@onready var disarmedPosition = button.rotation_degrees.y # Normally closed because safety is safe
@onready var armedPosition = disarmedPosition - 90
var armTween
var pushTween
var tag: String

func _arm():
	if armTween:
		armTween.kill()
	armTween = create_tween()
	var target = armedPosition if armed else disarmedPosition
	armTween.tween_property(button, "rotation_degrees:y", target, 0.05)

func _press(dx):
	if pushTween:
		pushTween.kill()
	pushTween = create_tween().set_parallel(true)
	pushTween.tween_property(button, "position:y", normalButtonHeight - dx, 0.06)

func _ready():
	breaker = Plant.get(breakerName)
	tag = equipmentTag + ".roto"
	Plant.registry[tag] = self
	collideArea.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	collideArea.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	if breaker == null:
		push_error("Breaker na kaput")
		return
		
	closed = not breaker.isClosed()
	if closed: # Something went terribly wrong with the sim if this is true
		button.position.y = normalButtonHeight - 0.003
		push_error(self.name + " was closed from the sim for some reason")
	collideArea.input_ray_pickable = true
	collideArea.input_event.connect(_on_input_event)

func _process(_dt):
	if breaker == null:
		return
	if armed != armedShown:
		armedShown = armed
		_arm()
	var c = not breaker.isClosed()
	if c != closed:
		closed = c
		_press(0.003 if closed else 0.0)
		if closed:
			sound.play()

func _on_input_event(_camera, event, _pos, _normal, _shape_idx):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if event.shift_pressed and armed and not closed:
			Plant.command(tag, "armed", [false])
		elif event.shift_pressed and armed and closed: # reset
			Plant.command(tag, "armed", [false])
			Plant.command(breakerName, "close")
		elif not armed:
			Plant.command(tag, "armed", [true])
		elif armed and not closed:
			Plant.command(breakerName, "open")
		else: # reset
			Plant.command(tag, "armed", [false])
			Plant.command(breakerName, "close")
