class_name BindButton
extends Button
signal value_changed

@export var default: InputEvent
var value: InputEvent
var listening: bool = false

func _ready() -> void:
	pressed.connect(func():
		listening = true
		text = "PRESS A KEY"
	)
	$Reset.pressed.connect(func(): 
		apply(default)
	)
	if default:
		set_value(default)

func set_value(v: InputEvent):
	value = v
	text = _label(v)
	$Reset.visible = _label(v) != _label(default)

func _label(e: InputEvent) -> String:
	if e is InputEventKey and e.physical_keycode != 0:
		return e.as_text_physical_keycode().to_upper()
	return e.as_text().to_upper()

func apply(v: InputEvent):
	set_value(v)
	value_changed.emit(v)

func _input(event: InputEvent) -> void:
	if not listening or not event.is_pressed() or event is InputEventMouseMotion:
		return
	if not (event is InputEventKey or event is InputEventMouseButton):
		return
	get_viewport().set_input_as_handled()
	listening = false
	if event is InputEventKey and event.keycode == KEY_ESCAPE:
		set_value(value)
	else:
		apply(event)
