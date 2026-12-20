class_name SteamHeader
extends IdealContainer

var pressureMPa: float = 0.0
var pressurekPa: float = 0.0
var prevSteamMass: float = 0.0
var steamFlowKgs: float = 0.0
var moisture: float = 0.0 # liquid fraction of the steam going down the lines, from SG carryover
var moistureTarget: float = 0.0
const MOISTURE_TAU = 25.0 # s, how long wet steam takes to clear once carryover stops

func step(dt):
	moisture += (moistureTarget - moisture) * (1.0 - exp(-dt / MOISTURE_TAU))
	pressureMPa = getPressure() / 1.0e6
	pressurekPa = getPressure() / 1.0e3
	if dt > 0.0:
		var flow = (contents.get(Common.Materials.H2O, 0.0) - prevSteamMass) / dt
		steamFlowKgs += (flow - steamFlowKgs) * (1.0 - exp(-dt / 2.0))
	prevSteamMass = contents.get(Common.Materials.H2O, 0.0)

func getSteamFlow():
	return steamFlowKgs
