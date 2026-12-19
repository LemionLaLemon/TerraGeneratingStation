class_name SteamGenerator
extends GenericContainer

const HFG = 1.6e6
const VENT_PA = 101325.0 # atmospheric 

var steam
const HEIGHT = 20.0 # m, overall height; a Westinghouse Model F is 20.6 m. Level 0..HEIGHT is the instrument span

var level: float = 0.0 # fraction of the vessel volume
var levelM: float = 0.0 # m
var steamFlowKgs: float = 0.0
var boiled: float = 0.0

func _init(Elevation, Temperature, Steam, Volume = 1.0, Contents = {}):
	super(Elevation, Temperature, Volume, Contents)
	steam = Steam
	vessel_cap = 1.0e8
	ratedPressure = 8.0e6 # 8 MPa

func getPressure():
	return steam.getPressure()

func addHeat(q):
	var cap = heat_capacity()
	if cap <= 0.0:
		return
	var tb = Common.Tsat(max(getPressure(), VENT_PA))
	if temperature < tb:
		var used = min(q, (tb - temperature) * cap)
		temperature += used / cap
		q -= used
	if q > 0.0:
		_boil(q)

func _boil(q):
	var mass = take(Common.Materials.H2O, q / HFG)
	if mass > 0.0:
		steam.add(Common.Materials.H2O, mass, Common.Tsat(max(getPressure(), VENT_PA)))
		boiled += mass
	var leftover = q - mass * HFG
	if leftover > 0.0 and heat_capacity() > 0.0:
		temperature += leftover / heat_capacity()

func step(dt):
	var tb = Common.Tsat(max(getPressure(), VENT_PA))
	if temperature > tb and contents.get(Common.Materials.H2O, 0.0) > 0.0:
		var excess = (temperature - tb) * heat_capacity()
		temperature = tb
		_boil(excess)
	level = fill_fraction()
	levelM = level * HEIGHT
	steamFlowKgs = boiled / max(dt, 0.0001)
	boiled = 0.0
