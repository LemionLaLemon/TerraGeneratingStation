extends Node3D

@export var condition: String = ""
@export var interval: float = 0.1

@onready var lamp = $Lamp

var expr = Expression.new()
var t = 0.0
var _base: Material

func _ready():
	t = randf() * interval
	if condition != "" and expr.parse(condition) != OK:
		push_error("Lamp na kaput")
	_base = lamp.get_active_material(0)

func _process(dt):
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
	FixPerformance.shared_material(lamp, 0, _base, {"albedo_color": Color("FFFFFF") if on else Color("7d7d7d"), "emission_enabled": on})
