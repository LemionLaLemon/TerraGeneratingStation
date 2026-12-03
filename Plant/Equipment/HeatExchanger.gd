class_name HeatExchanger # Tube and shell HX
extends RefCounted

var hot
var cold
var ua: float
var pump

func _init(Hot, Cold, UA):
	hot = Hot
	cold = Cold
	ua = UA

func step(dt):
	var dTemp = hot.temperature - cold.temperature
	if dTemp <= 0.0:
		return
	var capH = hot.heat_capacity()
	var capC = cold.heat_capacity()
	if capH <= 0.0 or capC <= 0.0:
		return
	var f = 1.0
	if pump:
		f = max(0.05, pump.getRpm() / pump.getRatedRPM())
	var q = min(ua * f * dTemp * dt, dTemp * capH * capC / (capH + capC))
	hot.temperature -= q / capH
	cold.addHeat(q)
