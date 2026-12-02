extends TextureRect

@export var minX: float = 0.0
@export var maxX: float = 0.0
@export var minValue: float = 0.0
@export var maxValue: float = 0.0
@export var expression: String = ""
var expr = Expression.new()

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	expr.parse(expression)

func update():
	var v = expr.execute([], Plant)
	if expr.has_execute_failed() or not (v is float or v is int):
		return
	position.x = remap(clamp(v, minValue, maxValue), minValue, maxValue, minX, maxX)
