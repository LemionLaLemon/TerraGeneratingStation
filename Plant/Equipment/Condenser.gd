class_name Condenser
extends GenericContainer

var cw
var ua
var vacuumPa: float = 7000.0
var pumps = []
var hotwellLevel: float = 0.0

func _init(Elevation, Temperature, Volume, Contents, CW, UA):
	super(Elevation, Temperature, Volume, Contents)
	cw = CW
	ua = UA
	vessel_cap = 5.0e7 
	height = 2.0 # m, what the HMIs and the low-level annunciator already used

func getHotwellLevel():
	return hotwellLevel * height # m, the condenser is 2 m tall

func getPressure():
	return vacuumPa

func _pumpFactor():
	if pumps.is_empty():
		return 1.0
	var f = 0.0
	for pump in pumps:
		f += pump.getRpm() / pump.getRatedRpm()
	return max(0.05, f / pumps.size())

func step(dt):
	var deltTemp = temperature - cw.temperature
	if deltTemp > 0.0 and cw != null:
		var capH = heat_capacity()
		var capC = cw.heat_capacity()
		if capH > 0.0 and capC > 0.0:
			var q = min(ua * _pumpFactor() * deltTemp * dt, deltTemp * capH * capC / (capH + capC))
			temperature -= q / capH
			cw.addHeat(q)
	vacuumPa = Common.Psat(temperature)
	hotwellLevel = fill_fraction()
