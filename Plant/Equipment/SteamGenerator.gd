class_name SteamGenerator
extends GenericContainer

const HFG = 1.6e6
const VENT_PA = 101325.0 # atmospheric 

var steam
const HEIGHT = 20.0 # m, overall height; a Westinghouse Model F is 20.6 m. Level 0..HEIGHT is the instrument span

var level: float = 0.0 # fraction of the vessel volume
var levelM: float = 0.0 # m
const OVERFLOW_LEVEL = 18.0 # m, the steam outlet / separators; water pushed above this is carried into the steam lines
var inflowKgs: float = 0.0 # feedwater going in, smoothed
var carryKgs: float = 0.0 # liquid carried over into the steam header
var _fed: float = 0.0
var steamFlowKgs: float = 0.0
var boiled: float = 0.0

func _init(Elevation, Temperature, Steam, Volume = 1.0, Contents = {}):
	super(Elevation, Temperature, Volume, Contents)
	steam = Steam
	vessel_cap = 1.0e8
	height = HEIGHT
	ratedPressure = 8.0e6 # 8 MPa

func getPressure():
	return steam.getPressure()

func add(stuff, amount, temp = temperature):
	var got = super(stuff, amount, temp)
	if stuff == Common.Materials.H2O:
		_fed += got
	return got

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
	# Carryover: the pumps shove water through the separators once the level is above the outlet, so it depends on how hard
	# the pumps are pushing (feed flow) and how far past the outlet the level is. A full SG with no feed flow just sits there.
	var d = max(dt, 0.0001)
	inflowKgs += (_fed / d - inflowKgs) * (1.0 - exp(-d / 2.0))
	_fed = 0.0
	carryKgs = 0.0
	if levelM > OVERFLOW_LEVEL:
		var over = clamp((levelM - OVERFLOW_LEVEL) / (HEIGHT - OVERFLOW_LEVEL), 0.0, 1.0)
		var got = take(Common.Materials.H2O, inflowKgs * over * d)
		if got > 0.0:
			steam.add(Common.Materials.H2O, got, steam.temperature)
		carryKgs = got / d
	if steam != null and "moistureTarget" in steam:
		steam.moistureTarget = carryKgs / (carryKgs + max(steamFlowKgs, 1.0))
