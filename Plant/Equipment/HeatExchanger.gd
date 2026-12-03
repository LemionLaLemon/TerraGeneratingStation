class_name HeatExchanger # Tube and shell HX
extends RefCounted

var hot
var cold
var ua: float
var pumps = []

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
	if pumps.size() > 0:
		f = 0.0
		for pump in pumps:
				f += pump.getRpm() / pump.getRatedRpm()
		f = max(0.05, f / pumps.size())
	var q = min(ua * f * dTemp * dt, dTemp * capH * capC / (capH + capC))
	hot.temperature -= q / capH
	cold.addHeat(q)
