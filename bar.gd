@tool
extends Node3D

var expr = Expression.new()

@export var expression: String = "":
	set(v):
		expression = v
		expr.parse(expression)
@export var minValue: float = 0.0:
	set(v):
		minValue = v
@export var maxValue: float = 100.0:
	set(v):
		maxValue = v
@export var previewValue: float = 10.0:
	set(v):
		previewValue = v
		setValue(v)

@onready var bars = $Bar/SubViewport

func _ready():
	expr.parse(expression)
	setValue(previewValue)

func _process(_dt):
	if Engine.is_editor_hint():
		return
	var v = expr.execute([], Plant)
	if expr.has_execute_failed() or not (v is float or v is int):
		return
	setValue(v)

func valueToY(v):
	return int(remap(v, minValue, maxValue, 0, 20))

func setValue(value):
	if not is_node_ready():
		return
	var v = valueToY(value)
	for bar in bars.get_children():
		if int(bar.name) <= v:
			bar.color = Color("ff0000")
		else:
			bar.color = Color("343434")
