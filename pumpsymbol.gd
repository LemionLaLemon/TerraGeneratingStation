extends Node3D

@export var condition: String = ""
@export var interval: float = 0.1

@onready var lamp = $Cylinder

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

	var on = bool(expr.execute([], Plant))
	var c := Color("f52900") if on else Color("63f500")
	FixPerformance.shared_material(lamp, 0, _base, {"albedo_color": c, "emission": c})
