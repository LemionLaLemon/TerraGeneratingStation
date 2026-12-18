extends Node3D

@export var condition: String = ""
@export var floatCondition: String = ""
@export var interval: float = 0.1

@onready var lampRed = $Lamp_001
@onready var lampGreen = $Lamp

var expr = Expression.new()
var floatexpr = Expression.new()
var t = 0.0

var _redBase: Material
var _greenBase: Material

func _ready():
	t = randf() * interval
	if (condition != "" and expr.parse(condition) != OK) or (floatCondition != "" and floatexpr.parse(floatCondition) != OK):
		push_error("Lamp na kaput")
	_redBase = lampRed.get_active_material(0)
	_greenBase = lampGreen.get_active_material(0)

func _show(red: Color, redOn: bool, green: Color, greenOn: bool):
	FixPerformance.shared_material(lampRed, 0, _redBase, {"albedo_color": red, "emission_enabled": redOn})
	FixPerformance.shared_material(lampGreen, 0, _greenBase, {"albedo_color": green, "emission_enabled": greenOn})

func _process(dt):
	t += dt
	if t < interval:
		return
	t = 0.0
	if not condition == "":
		var on = bool(expr.execute([], Plant))
		_show(Color("FF0000") if on else Color("7d0000"), on, Color("007d00") if on else Color("00FF00"), not on)
	if not floatCondition == "":
		var pos = float(floatexpr.execute([], Plant))
		if pos == 0:
			_show(Color("7d0000"), false, Color("00FF00"), true)
		elif pos == 1:
			_show(Color("FF0000"), true, Color("007d00"), false)
		else:
			_show(Color("FF0000"), true, Color("00FF00"), true)
