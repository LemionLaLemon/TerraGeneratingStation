@tool
extends Node3D

var modules = []
var moduleCount: int = 0
var segmentData = {
	"0": ["a", "b", "c", "d", "e", "f"],
	"1": ["b", "c"],
	"2": ["a", "b", "d", "e", "g"],
	"3": ["a", "b", "c", "d", "g"],
	"4": ["b", "c", "f", "g"],
	"5": ["a", "c", "d", "f", "g"],
	"6": ["a", "c", "d", "e", "f", "g"],
	"7": ["a", "b", "c"],
	"8": ["a", "b", "c", "d", "e", "f", "g"],
	"9": ["a", "b", "c", "d", "f", "g"],
	"_": ["d"],
	"L": ["d", "e", "f"],
	"E": ["a", "d", "e", "f", "g"],
	"r": ["e", "g"],
	"o": ["c", "d", "e", "g"]
}
var litColor = Color("FF0000")
var unlitColor = Color("320000")

@export var expression: String = "":
	set(v):
		expression = v
		expr.parse(expression)
@export var defaultValue: String = "0":
	set(v):
		defaultValue = v
		if is_node_ready(): # before _ready there are no modules yet; _ready shows it
			setValue(v)
var expr = Expression.new()

func _ready() -> void:
	for module in get_children():
		modules.append(module)
		for segment in module.get_children():
			segment.set_meta("base", segment.get_active_material(0))
		moduleCount += 1
	expr.parse(expression)
	setValue(defaultValue) # also in the editor, so the preview shows the default value
	if Engine.is_editor_hint():
		return

func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	
	var v = expr.execute([], Plant)
	setValue(str(v))

func setValue(value):
	value = str(value)
	var displayValue = value.split(".")[0]
	if displayValue.length() > modules.size():
		displayValue = "0L_" # Ol. for Overload (looks the same on a 7 segment)
	displayValue = displayValue.lpad(modules.size(), " ")
	for module in range(displayValue.length() - 1, -1, -1):
		if module >= modules.size():
			continue
		for segment in modules[module].get_children(): # Clear color
			if segment.name == "Cube":
				continue
			var lit: bool = not segmentData.get(displayValue[module]) == null and segment.name in segmentData.get(displayValue[module])
			FixPerformance.shared_material(segment, 0, segment.get_meta("base"), {"albedo_color": litColor if lit else unlitColor})
