class_name Link
extends RefCounted

var gates = []
var source
var sink
var max_flow_kgs: float = 1.0
var flow_kgs: float = 0.0
var coefficient: float = 1 # kg/s per sqrt(mass)

var head_override: Callable # optional: gives the driving head (m) for lines that are pressure driven, not gravity driven

func _head():
	if head_override.is_valid():
		return head_override.call()
	return source.elevation - sink.elevation

func _init(from, to, max_flow = 1.0):
	source = from
	sink = to
	max_flow_kgs  = max_flow

func _gateFactor():
	var f = 1.0
	for gate in gates:
		if gate.has_method("getPosition"):
			f *= gate.getPosition()
		elif not gate.isOpen():
			return 0.0
	return f

func _capacity():
	var f = _gateFactor()
	if f <= 0.0:
		return 0.0
	return f * _baseCapacity()

func _baseCapacity():
	if source is IdealContainer or sink is IdealContainer:
		var dp = source.getPressure() - sink.getPressure()
		if dp <= 0.0:
			return 0.0
		return min(coefficient * sqrt(dp), max_flow_kgs)
		if _head() <= 0.0:
			return 0.0
	return min(coefficient * sqrt(_head()), max_flow_kgs)

func step(dt):
	var mass = source.total_mass()
	if mass <= 0.0:
		flow_kgs = 0.0
		return
	
	var cap = _capacity()
	if not (cap > 0.0):
		flow_kgs = 0.0
		return
	
	var amount = min(cap * dt, mass)
	var fraction = amount / mass
	for stuff in source.contents.keys():
		var got = source.take(stuff, source.contents[stuff] * fraction)
		source.add(stuff, got - sink.add(stuff, got, source.temperature))
		flow_kgs = amount / dt
