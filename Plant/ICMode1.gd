extends RefCounted
# Plasma initial condition 1, taken as far as the turbine on the grid.
#
# The plant starts cold and dark. This sets the state an operator would have after the whole startup: plasma started,
# primary and secondary loops hot, steam header at its bypass setpoint, turbine rolled to 1800 rpm and paralleled to
# the grid at full load. Everything here is a state or a command; the physics takes it from there.
# Called once by plant.gd when ICMODE1 closes. `P` is the Plant node.

const STEAM_MPA = 6.5 # header pressure, the bypass valves' setpoint
const PRIMARY_APPROACH_K = 25.0 # primary loop above the SG boiling temperature
const PREHEAT_LOOP_C = 230.0 # divertor preheat loop
const HP_FEED_C = 190.0 # feedwater leaving the HP heater
const LP_FEED_C = 60.0 # condensate leaving the condenser
const LOAD_MW = 220.0 # DEH load setpoint
const TURBINE_VALVE_POS = 0.86 # control valve opening that passes the steam for LOAD_MW at the header pressure (about 233 kg/s)

static func apply(P) -> void:
	_plasma(P)
	_cooling_water(P)
	_secondary(P)
	_turbine(P)

# --- plasma: vacuum, magnets, loops, beams and gas as the plasma start needs them ---------------------------------------
static func _plasma(P) -> void:
	P.V_204.close()
	P.V_205.close()
	P.P_204Breaker.close()
	P.P_205Breaker.close()
	P.C_206.setAuto()
	P.C_206.setDemand(20)
	P.C_207.setAuto()
	P.C_207.setDemand(20)
	P.EFMagnetController.auto = true
	P.EFMagnetController.setDemand(0)
	P.EFMagnetController.setpoint = 0.0
	P.CB_502.close()
	P.TFMagnetController.setDemand(13000)
	P.TFMagnet.current = 13000
	P.CSMagnet.current = -10000
	P.CB_500.close()
	P.CB_504.close()
	P.CSDischargeButton.close()
	P.RCPABreaker.close()
	P.RCPBBreaker.close()
	P.ReactorCoolantPumpA.rpm = P.ReactorCoolantPumpA.getRatedRpm()
	P.ReactorCoolantPumpB.rpm = P.ReactorCoolantPumpB.getRatedRpm()
	P.DPHABreaker.close()
	P.DPHBBreaker.close()
	P.DivertorPreheatPumpA.rpm = P.DivertorPreheatPumpA.getRatedRpm()
	P.DivertorPreheatPumpB.rpm = P.DivertorPreheatPumpB.getRatedRpm()
	P.NeutralBeamCController.setDemand(10)
	P.NeutralBeamDController.setDemand(10)
	P.NeutralBeamCBreaker.close()
	P.NeutralBeamDBreaker.close()
	P.GasPuffingAController.auto = true
	P.GasPuffingAController.setpoint = 2.5
	P.GasPuffingABreaker.close()
	P.GasPuffingBController.auto = true
	P.GasPuffingBController.setpoint = 2.5
	P.GasPuffingBBreaker.close()

static func _run(pump) -> void:
	pump.rpm = pump.getRatedRpm()

# --- circulating water: one pump carries the whole heat load, the other is the standby ---------------------------------------
static func _cooling_water(P) -> void:
	P.CondCircPumpABreaker.close()
	P.CondCircPumpBBreaker.open()
	_run(P.CondCircPumpA)

# --- secondary: hot loops, boiling SG at the bypass setpoint pressure, level on auto ------------------------------------
static func _secondary(P) -> void:
	var tsat = Common.Tsat(STEAM_MPA * 1.0e6)
	var water = Common.Info[Common.Materials.H2O].Density

	# steam header: solve the mass that gives the setpoint pressure at saturation
	P.MainSteam.temperature = tsat
	P.MainSteam.contents = {Common.Materials.H2O: 1.0}
	P.MainSteam.contents[Common.Materials.H2O] = STEAM_MPA * 1.0e6 / P.MainSteam.getPressure()
	P.MainSteam.moisture = 0.0
	P.MainSteam.moistureTarget = 0.0

	# steam generator at the level setpoint, boiling at the header pressure
	P.SGSecondary.temperature = tsat
	P.SGSecondary.contents = {Common.Materials.H2O: P.SG_LEVEL_SETPOINT / P.SGSecondary.height * P.SGSecondary.volume * water}

	# heat loops above the boiling temperature so the heat flows the right way
	P.PrimaryHeatLoop.temperature = tsat + PRIMARY_APPROACH_K
	P.PreheatingHeatLoop.temperature = Units.CtoK(PREHEAT_LOOP_C)
	P.HighPressureFeedwater.temperature = Units.CtoK(HP_FEED_C)
	P.LowPressureFeedwater.temperature = Units.CtoK(LP_FEED_C)

	# condensate and feed, both trains: at full plasma power one train (150 kg/s) cannot keep up with the boil-off.
	# CV-704 holds the SG level on auto
	for pump in [P.CondensatePumpA, P.CondensatePumpB, P.FeedwaterPumpA, P.FeedwaterPumpB]:
		pump.supply.close()
		_run(pump)
	P.V704.close() # commanded open, the controller sets how far
	P.V704.position = 0.1
	P.V704Controller.setpoint = P.SG_LEVEL_SETPOINT
	P.V704Controller.setAuto()
	P.V703Controller.setpoint = P.SG_LEVEL_SETPOINT
	P.V703Controller.setManual()
	P.V703Controller.setDemand(0.0)
	P.V705.close() # commanded open; C-705 holds the CST at its normal level (closed while it is above it)
	P.V705Controller.setpoint = P.CST_LEVEL_SETPOINT
	P.V705Controller.setAuto()

# --- turbine: rolled, excited and paralleled to the grid at LOAD_MW, governor on load control --------------------
static func _turbine(P) -> void:
	var T = P.MainTurbine
	P.TurbineStopValveBreaker.close()
	P.TurbineControlValveBreaker.close()
	P.TurbineStopValve.close() # commanded open
	P.TurbineStopValve.position = 1.0
	P.TurbineControlValve.close()
	P.TurbineControlValve.position = TURBINE_VALVE_POS
	P.TurbineController.out = TURBINE_VALVE_POS
	P.TurbineController._i = TURBINE_VALVE_POS
	P.TurbineController.setAuto()
	P.TurbineController.setpoint = LOAD_MW
	T.tripped = false
	T.tripReason = ""
	T.opc = false
	T.speedTarget = T.getRatedRpm()
	T.speedRef = T.getRatedRpm()
	T.rpm = T.getRatedRpm()
	T.excited = true
	T.synchronized = true
	T.motoringT = 0.0
	T._lastPidMode = T.MODE_LOAD # already in load control: otherwise the DEH resets the setpoint to its 10 MW initial load
	P.K20.close()
	P.GeneratorSyncBreaker.close()
