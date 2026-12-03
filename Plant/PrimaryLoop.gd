class_name PrimaryLoop
extends PerfectContainer

var source
var heatProp

func step(dt):
	temperature += source.get(heatProp) * dt / heat_capacity()
