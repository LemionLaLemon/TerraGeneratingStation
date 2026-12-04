extends Node3D

@export var condition: String = ""
@export var interval: float = 0.1

@onready var lamp = $Cylinder

var expr = Expression.new()
var t = 0.0

func _ready():
	t = randf() * interval
	if condition != "" and expr.parse(condition) != OK:
		push_error("Lamp na kaput")
	lamp.set_surface_override_material(0, lamp.get_active_material(0).duplicate())

func _process(dt):
	t += dt
	if t < interval:
		return
	t = 0.0

	var on = bool(expr.execute([], Plant))
	lamp.get_surface_override_material(0).albedo_color = Color("63f500") if not on else Color("f52900")
	lamp.get_surface_override_material(0).emission = Color("63f500") if not on else Color("f52900")
