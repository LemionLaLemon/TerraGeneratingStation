@tool
extends Node3D

@export_multiline var label: String = "":
	set(value):
		label = value
		if is_node_ready():
			$Label.text = value
@export var condition: String = ""
@export var interval: float = 0.1

@onready var lamp = $Cube

var expr = Expression.new()
var t = 0.0
var _base: Material

func _ready():
	$Label.text = label
	t = randf() * interval
	if condition != "" and expr.parse(condition) != OK:
		push_error("Lamp na kaput")
	_base = lamp.get_active_material(1)

func _process(dt):
	if Engine.is_editor_hint():
		return
	t += dt
	if t < interval:
		return
	t = 0.0
	if condition == "":
		_show(false)
		return

	var on = bool(expr.execute([], Plant))
	_show(on)

func _show(on: bool):
	FixPerformance.shared_material(lamp, 1, _base, {"albedo_color": Color("FFFFFF") if on else Color("7d7d7d"), "emission_enabled": on})
