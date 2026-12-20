extends Node
signal reset_a
signal reset_b

var registry = {}

const AMBIENT_TEMPERATURE = 25 # DEG C

# Environment
var TGSAtmosphere
var VesselBreak # Link atmosphere -> tokamak. VesselBreak.max_flow_kgs is the break size (0 = intact)

# Electrical
var Grid
var TR_S1 # Startup transformer
var TR_S1_Secondary # To split to two buses
var CB_TR_S1_A # "Control" Breaker Grid <-> Bus A Tie
var CB_TR_S1_B
var BusA
var BusB
var TR_S2
var TR_S2_Secondary
var CB_TR_S2_C
var CB_TR_S2_D
var BusC
var BusD

# Condensate Storage Tank
var CST

# Blending stage
var BananaHopper
var BananaBlenderBreaker
var BananaBlender
var BananaConveyorBreaker
var BananaConveyor

# Separating stage
var PulpSieve
var PulpTank

# Distillation stage
var SludgeTank
var PulpPump
var PulpPumpBreaker
var PulpStill
var PulpStillBreaker
var WaterTank
var SludgePump
var SludgePumpBreaker
var SludgeValve
var SludgeValveBreaker

# Separating stage 2
var SeparatorGirdlerSeparator
var SeparatorGirdlerSeparatorBreaker
var SeparatorProduct
var SeparatorEffluent
var SeparatorRecirculationIsolationValve
var SeparatorRecirculationIsolationValveBreaker
var SeparatorRecirculationPump
var SeparatorRecirculationPumpBreaker
var SeparatorSourcePump
var SeparatorSourcePumpBreaker
var SeparatorEffluentDischargeToRadwastePump
var SeparatorEffluentDischargeToRadwastePumpBreaker
var SeparatorEffluentDischargeToRadwasteIsolationValve
var SeparatorEffluentDischargeToRadwasteIsolationValveBreaker

# Electrolysis
var D2Electrolyser
var D2ElectrolyserBreaker
var D2ElectrolyserFeedPump
var D2ElectrolyserFeedPumpBreaker
var DeuteriumTank
var OxygenVent

# Primary Systems
var TerraTokamak
# Vacuums
var P_200
var P_201
var P_202
var P_203
var P_204
var P_205
var P_200Breaker
var P_201Breaker
var P_202Breaker
var P_203Breaker
var P_204Breaker
var P_205Breaker

var V_200
var V_201
var V_202
var V_203
var V_204
var V_205
var V_206 # CV
var V_207 # CV
var V_206Breaker
var V_207Breaker
var C_206
var C_207
var V_200Breaker
var V_201Breaker
var V_202Breaker
var V_203Breaker
var V_204Breaker
var V_205Breaker

# Toroidal Field Magnets
var CB_500
var CB_501
var TFPowerSupply
var TFDumpResistor
var TFMagnet
var TFMagnetTripRelay
var TFMagnetController

# Equlibrium Field Magnets
var CB_502
var CB_503
var EFPowerSupply
var EFDumpResistor
var EFMagnet
var EFMagnetTripRelay
var EFMagnetController

# Central Solenoid
var CB_504
var CB_505
var CSPowerSupply
var CSDumpResistor
var CSMagnet
var CSMagnetTripRelay
var CSMagnetController
var IpController
const IP_FLATTOP_SP = 14.0e6 # A, plasma current held by IpController after CS discharge
const IP_KP = 3.0e-8 # tuned with beams on and EF closed at 2.2 MA; 4e-8 overshoots shift into the RPS trip
const IP_KI = 1.5e-9

# Central Solenoid
var CB_506
var CB_507
var VSPowerSupply
var VSDumpResistor
var VSMagnet
var VSMagnetTripRelay
var VSMagnetController

# Neutral Beams
var NeutralBeamC
var NeutralBeamD
var NeutralBeamCBreaker
var NeutralBeamDBreaker
var NeutralBeamCController
var NeutralBeamDController

# Gas Puffing
var GasPuffingABreaker
var GasPuffingBBreaker
var GasPuffingAValve
var GasPuffingBValve
var GasPuffingAController
var GasPuffingBController

# Primary Loop
var PrimaryHeatLoop
var PreheatingHeatLoop
var ReactorCoolantPumpA
var ReactorCoolantPumpB
var RCPABreaker
var RCPBBreaker
var DivertorPreheatPumpA
var DivertorPreheatPumpB
var DPHABreaker
var DPHBBreaker
# PWR primary loops sure are boringly simple...
# Just recirculation within the loop to move heat

# Secondary Loop
# Containers are the nodes, exchangers (heat) and pumps/links (water) are the edges
var SGSecondary # boiling side of the steam generator (SteamGenerator)
var MainSteam # steam header (SteamHeader)
var MainCondenser
var LowPressureFeedwater # between the condensate pumps and the feedwater pumps
var HighPressureFeedwater # between the feedwater pumps and the SG
var SG # Steam Generator: PrimaryHeatLoop -> SGSecondary
var LowPressureFeedwaterHeater # turbine bleed steam -> LowPressureFeedwater
var HighPressureFeedwaterHeater # PreheatingHeatLoop -> HighPressureFeedwater
var CondensatePumpA
var CondensatePumpB
var CondensatePumpABreaker
var CondensatePumpBBreaker
var FeedwaterPumpA
var FeedwaterPumpB
var FeedwaterPumpABreaker
var FeedwaterPumpBBreaker
var V701 # Condensate Startup Bypass
var V703 # Startup Feed Control Valve
var AuxFeedwaterPumpA
var AuxFeedwaterPumpB
var AuxFeedwaterPumpABreaker
var AuxFeedwaterPumpBBreaker
var V700 # Bypass to Feed Preheater
var V704 # Feed Control Valve
var V703Controller # SG level, startup feed (C-703)
var V704Controller # SG level, main feed (C-704)
var V702 # Bypass to Condenser (liquid drain of the SG to the hotwell)
var V705 # Condensate Reject to CST (taken off after the condensate pumps)
var V705Controller # CST level (C-705)
var V720 # steam generator relief valves, on the main steam header, vent to atmosphere (ReliefValve)
var V721
var V722 # ADS
var V723
var V724 # ADS
var V725

# Turbine Systems
var MainTurbine
var TurbineStopValveBreaker
var TurbineStopValve
var TurbineControlValveBreaker
var TurbineControlValve
var TurbineController # control (governor) valve

var TerraLake
var CondenserCW
var CondCircPumpABreaker
var CondCircPumpBBreaker
var CondCircPumpA
var CondCircPumpB

var TurbineStopButton
var Turbine500Button
var Turbine1000Button
var Turbine1500Button
var Turbine1800Button
var TurbineTripButton
var TurbineResetButton
var TurbineSpeedRaiseButton
var speedLamps = [false, false, false, false, false] # what the speed radio group last drove
const TRIM_RPM = 1.0 # per press
var TurbineSpeedLowerButton

var BPVA
var BPVB
var BPVC
var BPVD
var BPVAController
var BPVBController
var BPVCController
var BPVDController

# Residual Gas Analyzer
var RGAIsolValveBreaker
var RGAIsolValve
var FilamentBreaker
var RGA
var RGAPanRightBreaker
var RGAPanLeftBreaker
var RGARunButton # Mass Sweep RUN / HOLD, a radio pair (the lit one is the state)
var RGAHoldButton
var RGATrendRunButton # Trend View RUN / HOLD, same radio pair idea
var RGATrendHoldButton
var RGAMassGraphUpdateBreaker
var RGAMassCursorEnableBreaker
var RGAMassCursorLeftBreaker
var RGAMassCursorRightBreaker

var SynchroscopeBreaker

var BusN
var GeneratorSyncBreaker

# Radwaste
var EquipmentDrainCollectorTank

# Sim parameter breakers
var Accel32x
var Accel64x
var GridBO
var ICMODE1 # Plasma Initial Condition
var RPSBypass
var VacuumBreak
var VacuumBreakLink
var GasPuffingStuckOpen
var ArgonInjectionFailure # failure: RPS argon injection does not fire
var LossOfDigitalControls
var SteamGeneratorRapidDisassembly
var SteamGeneratorLeakLink
var FeedwaterPumpsRapidDisassembly
var FeedwaterPumpsRapidDisassemblyTimer: float = 0.0

# "Breakers"
var CSPrechargeButton
var CSDischargeButton

# Reactor Protection Systems
var K1
var K2
var K3
var K4
var K5
var K6
var K7
var K13A
var K13B
var K14A
var K14B

# Turbine
var K20 # Reverse Power Trip Relay
var RPS

# Interlock Variables
var LastCSCurr: float = 0.0
var CSRate: float = 0.0

var links = []
var Annunciators # AnnunciatorBank: alarm state per tile, replicated

# Plant objects hold each other in cycles (links <-> equipment). Break them on quit so Godot
# doesn't report "resources still in use at exit".
func _exit_tree() -> void:
	var seen := {}
	var todo: Array = [self]
	while not todo.is_empty():
		var o: Object = todo.pop_back()
		if seen.has(o.get_instance_id()):
			continue
		seen[o.get_instance_id()] = true
		for p in o.get_property_list():
			if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var v = o.get(p.name)
			if v is RefCounted and v.get_script() != null:
				todo.append(v)
				if o != self:
					o.set(p.name, null)
			elif v is Array or v is Dictionary:
				for e in (v if v is Array else v.values()):
					if e is RefCounted and e.get_script() != null:
						todo.append(e)
				if o != self:
					v.clear()
	registry.clear()
	links.clear()

func _buildRegistry():
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = get(p.name)
			if v is Object:
				registry[p.name] = v

func _onNodeAdded(node: Node) -> void:
	if node.name == "PlasmaVolume" and node is MeshInstance3D:
		TerraTokamak.MaterialOverride = node.get_active_material(0)
		get_tree().node_added.disconnect(_onNodeAdded)

func _ready():
	setupPlant()
	Annunciators = AnnunciatorBank.new()
	_configureControllers()
	_buildRegistry()

# Setpoint range and raise/lower rate of every panel controller: [min, max, rate].
# controller.gd writes the same values from the scene when a panel loads, but a dedicated server
# has no scene, and PIDController's defaults (0..100, 0.1) clamp e.g. the turbine speed reference
# to 100 MW (about 818 rpm), so the numbers must live here too. Keep in step with scene.tscn.
const ICMode1 = preload("res://Plant/ICMode1.gd")
const CST_LEVEL_SETPOINT = 10.5 # m of CST.height (12 m): the normal level, 87.5 %, about 960 t
const SG_LEVEL_SETPOINT = 12.0 # m of SteamGenerator.HEIGHT (60 %), above the tube bundle

const CONTROLLER_RANGES = {
	"C_207": [0.0, 20.0, 0.1],
	"C_206": [0.0, 20.0, 0.1],
	"TFMagnetController": [0.0, 13000.0, 0.1],
	"VSMagnetController": [0.0, 10000.0, 0.1],
	"CSMagnetController": [-10000.0, 10000.0, 0.1],
	"EFMagnetController": [-2.0, 5.0, 0.1],
	"TurbineController": [0.0, 220.0, 0.1],
	"BPVAController": [0.0, 8.27, 1.0],
	"BPVBController": [0.0, 8.27, 1.0],
	"BPVCController": [0.0, 8.27, 1.0],
	"BPVDController": [0.0, 8.27, 1.0],
	"NeutralBeamCController": [0.0, 10.0, 0.1],
	"NeutralBeamDController": [0.0, 10.0, 0.1],
	"GasPuffingAController": [0.0, 8.0, 0.1],
	"GasPuffingBController": [0.0, 8.0, 0.1],
	"V703Controller": [0.0, 20.0, 0.01],
	"V704Controller": [0.0, 20.0, 0.01],
	"V705Controller": [0.0, 12.0, 0.01],
}

func _configureControllers() -> void:
	for tag in CONTROLLER_RANGES:
		var c = get(tag)
		if c == null:
			push_error("CONTROLLER_RANGES: no controller " + tag)
			continue
		c.demandMin = CONTROLLER_RANGES[tag][0]
		c.demandMax = CONTROLLER_RANGES[tag][1]
		c.holdRate = CONTROLLER_RANGES[tag][2]

func setupPlant() -> void:
	print(Common.Info[Common.Materials.Water].Density)
	Grid = Bus.new(230_000, 60, true)
	Accel32x = Breaker.new(Grid, null, false)
	Accel64x = Breaker.new(Grid, null, false)
	GridBO = Breaker.new(Grid, null, false)
	ICMODE1 = Breaker.new(Grid, null, false)
	RPSBypass = Breaker.new(Grid, null, false)
	LossOfDigitalControls = Breaker.new(Grid, null, false)
	VacuumBreak = Breaker.new(Grid, null, false)
	GasPuffingStuckOpen = Breaker.new(Grid, null, false)
	ArgonInjectionFailure = Breaker.new(Grid, null, false)
	SteamGeneratorRapidDisassembly = Breaker.new(Grid, null, false)
	FeedwaterPumpsRapidDisassembly = Breaker.new(Grid, null, false)
	# Environment
	TGSAtmosphere = Atmosphere.new(Units.CtoK(AMBIENT_TEMPERATURE))
	
	# Radwaste
	EquipmentDrainCollectorTank = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 50000) # temporary "infinite" volmume
	
	# Electrical
	TR_S1_Secondary = Bus.new(4160, 60, false) 
	BusA = Bus.new(4160, 60, false)
	BusB = Bus.new(4160, 60, false)
	
	TR_S2_Secondary = Bus.new(34500, 60, false)
	BusC = Bus.new(34500, 60, false)
	BusD = Bus.new(34500, 60, false)
	
	TR_S1 = Transformer.new(Grid, TR_S1_Secondary, 230_000, 4160)
	CB_TR_S1_A = Breaker.new(TR_S1_Secondary, BusA, true)
	CB_TR_S1_B = Breaker.new(TR_S1_Secondary, BusB, true)
	
	TR_S2 = Transformer.new(Grid, TR_S2_Secondary, 230_000, 34500)
	CB_TR_S2_C = Breaker.new(TR_S2_Secondary, BusC, true)
	CB_TR_S2_D = Breaker.new(TR_S2_Secondary, BusD, true)
	
	BananaBlenderBreaker = Breaker.new(BusA, null)
	BananaConveyorBreaker = Breaker.new(BusA, null)
	
	# Reactor Protection System
	K1 = Breaker.new(BusA, null, true)
	K2 = Breaker.new(BusA, null, true)
	K3 = Breaker.new(BusA, null, true)
	K4 = Breaker.new(BusA, null, true)
	K5 = Breaker.new(BusA, null, true)
	K6 = Breaker.new(BusA, null, true)
	K7 = Breaker.new(BusA, null, true)
	K13A = Breaker.new(BusA, null, true)
	K13B = Breaker.new(BusB, null, true)
	K14A = Breaker.new(BusA, null, true)
	K14B = Breaker.new(BusB, null, true)
	RPS = ReactorProtectionSystem.new(K14A, K14B, K13A, K13B, K1, K2, K3, K4, K5, K6, K7)
	reset_a.connect(RPS.resetRPSA)
	reset_b.connect(RPS.resetRPSB)
	
	# Condensate Storage
	CST = GenericContainer.new(0.0, Units.CtoK(AMBIENT_TEMPERATURE), 1100, {Common.Materials.H2O: 1.0e6}) # the steam cycle only boils H2O, so not natural Water
	
	# Blending stage
	BananaHopper = GenericContainer.new(8, Units.CtoK(AMBIENT_TEMPERATURE), 34500 / Common.Info[Common.Materials.Banana].Density, {Common.Materials.Banana: 5000})
	BananaBlender = Blender.new(2, Units.CtoK(AMBIENT_TEMPERATURE), BananaBlenderBreaker, 100 / Common.Info[Common.Materials.Banana].Density, 0.5)
	BananaConveyor = Conveyor.new(0, Units.CtoK(AMBIENT_TEMPERATURE), BananaConveyorBreaker, .05)
	links.append(BeltLink.new(BananaHopper, BananaBlender, BananaConveyor))
	
	# Separating stage
	PulpTank = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 100 / Common.Info[Common.Materials.Banana].Density)
	PulpSieve = Sieve.new(BananaBlender, PulpTank, 1.0, [Common.Materials.Pulp, Common.Materials.Water, Common.Materials.K40], true)
	links.append(PulpSieve)
	
	# Distillation stage
	PulpStillBreaker = Breaker.new(BusA, null, false)
	PulpPumpBreaker = Breaker.new(BusA, null, false)
	SludgeTank = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 100 / Common.Info[Common.Materials.Banana].Density)
	WaterTank = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 100 / Common.Info[Common.Materials.Banana].Density)
	PulpStill = Still.new(0, Units.CtoK(AMBIENT_TEMPERATURE), PulpStillBreaker, WaterTank)
	PulpPump = Pump.new(PulpTank, PulpStill, 1.0, PulpPumpBreaker, 15.0)
	PulpPump.ratedRpm = 450
	links.append(PulpPump)
	SludgeValveBreaker = Breaker.new(BusA, null, false)
	SludgePumpBreaker = Breaker.new(BusA, null, false)
	SludgeValve = MotorOperatedValve.new(SludgeValveBreaker)
	links.append(SludgeValve)
	SludgePump = Pump.new(PulpStill, SludgeTank, 1.0, SludgePumpBreaker)
	SludgePump.ratedRpm = 300
	SludgePump.gates.append(SludgeValve)
	links.append(SludgePump)
	
	# Separating stage 2
	SeparatorSourcePumpBreaker = Breaker.new(BusA, null, false)
	SeparatorRecirculationIsolationValveBreaker = Breaker.new(BusA, null, false)
	SeparatorRecirculationPumpBreaker = Breaker.new(BusA, null, false)
	SeparatorGirdlerSeparatorBreaker = Breaker.new(BusA, null, false)
	SeparatorEffluentDischargeToRadwasteIsolationValveBreaker = Breaker.new(BusA, null, false)
	SeparatorEffluentDischargeToRadwastePumpBreaker = Breaker.new(BusA, null, false)
	SeparatorProduct = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 0.002)
	SeparatorEffluent = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 0.2)
	SeparatorGirdlerSeparator = GirdlerSeparator.new(0, Units.CtoK(AMBIENT_TEMPERATURE), SeparatorGirdlerSeparatorBreaker, SeparatorProduct, SeparatorEffluent, 0.05)
	SeparatorSourcePump = Pump.new(WaterTank, SeparatorGirdlerSeparator, 1.0, SeparatorSourcePumpBreaker)
	SeparatorSourcePump.ratedRpm = 3560
	SeparatorRecirculationPump = Pump.new(SeparatorEffluent, SeparatorGirdlerSeparator, 1.0, SeparatorRecirculationPumpBreaker)
	SeparatorRecirculationPump.ratedRpm = 1780
	SeparatorRecirculationIsolationValve = MotorOperatedValve.new(SeparatorRecirculationIsolationValveBreaker)
	links.append(SeparatorRecirculationIsolationValve)
	SeparatorRecirculationPump.gates.append(SeparatorRecirculationIsolationValve)
	links.append(SeparatorSourcePump)
	links.append(SeparatorRecirculationPump)
	SeparatorEffluentDischargeToRadwastePump = Pump.new(SeparatorEffluent, EquipmentDrainCollectorTank, 1.0, SeparatorEffluentDischargeToRadwastePumpBreaker)
	SeparatorEffluentDischargeToRadwastePump.ratedRpm = 1780
	SeparatorEffluentDischargeToRadwasteIsolationValve = MotorOperatedValve.new(SeparatorEffluentDischargeToRadwasteIsolationValveBreaker)
	links.append(SeparatorEffluentDischargeToRadwasteIsolationValve)
	SeparatorEffluentDischargeToRadwastePump.gates.append(SeparatorEffluentDischargeToRadwasteIsolationValve)
	links.append(SeparatorEffluentDischargeToRadwastePump)
	
	# Electrolysis
	D2ElectrolyserBreaker = Breaker.new(BusB, null, false)
	D2ElectrolyserFeedPumpBreaker = Breaker.new(BusB, null, false)
	DeuteriumTank = IdealContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), Units.PsitoPa(10000), 1.0, {Common.Materials.D2: 120.0})
	OxygenVent = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 1_000_000_000)
	D2Electrolyser = Electrolyser.new(0, Units.CtoK(AMBIENT_TEMPERATURE), D2ElectrolyserBreaker, DeuteriumTank, OxygenVent)
	D2ElectrolyserFeedPump = Pump.new(SeparatorProduct, D2Electrolyser, 1.0, D2ElectrolyserFeedPumpBreaker, 5.0)
	D2ElectrolyserFeedPump.ratedRpm = 1725
	D2ElectrolyserFeedPump.ratedKw = 0.5
	links.append(D2ElectrolyserFeedPump)
	
	# Toroidal Field Magnet
	CB_500 = Breaker.new(BusC, null, false)
	CB_501 = Breaker.new(BusC, null, true)
	TFMagnetTripRelay = Breaker.new(BusC, null, true)
	TFPowerSupply = PowerSupply.new(CB_500, 300.0, 60000.0, 0.95)
	TFDumpResistor = DumpResistor.new(0.1, 50.0, Units.CtoK(AMBIENT_TEMPERATURE))
	TFMagnet = Magnet.new(TFPowerSupply, CB_501, TFDumpResistor, TFMagnetTripRelay, 4.0, 0.0001, 13000.0)
	TFMagnetController = PIDController.new(TFMagnet, "setpoint", TFMagnet, "current", 13000, 0, 0, 0)
	links.append(TFMagnetController)
	
	# Equilibrium Field Magnet
	CB_502 = Breaker.new(BusC, null, false)
	CB_503 = Breaker.new(BusC, null, true)
	EFMagnetTripRelay = Breaker.new(BusC, null, true)
	EFPowerSupply = PowerSupply.new(CB_502, 300.0, 60000.0, 0.95)
	EFDumpResistor = DumpResistor.new(0.1, 50.0, Units.CtoK(AMBIENT_TEMPERATURE))
	EFMagnet = Magnet.new(EFPowerSupply, CB_503, EFDumpResistor, EFMagnetTripRelay, 4.0, 0.0001, 10000.0)
	
	# Central Solenoid
	CB_504 = Breaker.new(BusD, null, false)
	CB_505 = Breaker.new(BusD, null, true)
	CSMagnetTripRelay = Breaker.new(BusD, null, true)
	CSPowerSupply = PowerSupply.new(CB_504, 600.0, 60000.0, 0.95)
	CSDumpResistor = DumpResistor.new(0.1, 50.0, Units.CtoK(AMBIENT_TEMPERATURE))
	CSMagnet = Magnet.new(CSPowerSupply, CB_505, CSDumpResistor, CSMagnetTripRelay, 4.0, 0.0001, 10000.0)
		
	# Vertical Stability
	CB_506 = Breaker.new(BusD, null, false)
	CB_507 = Breaker.new(BusD, null, true)
	VSMagnetTripRelay = Breaker.new(BusD, null, true)
	VSPowerSupply = PowerSupply.new(CB_506, 600.0, 60000.0, 0.95)
	VSDumpResistor = DumpResistor.new(0.1, 50.0, Units.CtoK(AMBIENT_TEMPERATURE))
	VSMagnet = Magnet.new(VSPowerSupply, CB_507, VSDumpResistor, VSMagnetTripRelay, 0.5, 0.0001, 10000.0)
	VSMagnetController = PIDController.new(VSMagnet, "setpoint", VSMagnet, "current", 10000, 0, 0, 0)
	links.append(VSMagnetController)
	
	# Primary Systems
	var plasma_mat = null
	var scene = get_tree().current_scene
	if scene:
		var pv = scene.find_child("PlasmaVolume", true, false)
		if pv:
			plasma_mat = pv.get_active_material(0)
	if plasma_mat == null:
		# Game scene isn't in the tree yet (menu loads it later): attach the material when it shows up.
		get_tree().node_added.connect(_onNodeAdded)
	TerraTokamak = Tokamak.new(8, Units.CtoK(AMBIENT_TEMPERATURE), Units.PsitoPa(30), TFMagnet, EFMagnet, CSMagnet, VSMagnet, plasma_mat, {Common.Materials.D2: 0.0003}) # Common.Materials.Air: 21400, 
	# Air leaking into the vessel from atmosphere (the vessel is below atmospheric, so it flows in). Failure: closed by VacuumBreak.
	VacuumBreakLink = Link.new(TGSAtmosphere, TerraTokamak, 0.0)
	links.append(VacuumBreakLink)
	
	# cringe controller needs tokamak
	CSMagnetController = PIDController.new(CSMagnet, "setpoint", CSMagnet, "current", 10000, 0, 0, 0)
	# Plasma current flat-top control: while discharging, this PID drives the CS controller's output (CS current demand).
	# It is stepped before CSMagnetController, which stays in manual and just applies the output.
	IpController = PIDController.new(CSMagnetController, "out", TerraTokamak, "plasmaCurrent", 1, IP_KP, IP_KI, 0.0)
	CSMagnetController.handoffTarget = IpController # the panel's AUTO / MAN button on the CS controller drives this one
	links.append(IpController)
	links.append(CSMagnetController)
	CSDischargeButton = Breaker.new(BusC, null, false)
	CSPrechargeButton = Breaker.new(BusC, null, false)
	EFMagnetController = PIDController.new(EFMagnet, "setpoint", TerraTokamak, "plasmaShift", 10000, -3000.0, 0, 0.0)
	EFMagnetController.setAuto()
	EFMagnetController.setDemand(0.0) # Shift M
	links.append(EFMagnetController)
	
	# Neutral Beams
	NeutralBeamCBreaker = Breaker.new(BusC, null, false)
	NeutralBeamDBreaker = Breaker.new(BusD, null, false)
	NeutralBeamC = NeutralBeam.new(NeutralBeamCBreaker, DeuteriumTank, 10.0e6, 1.0e5, 0.3)
	NeutralBeamD = NeutralBeam.new(NeutralBeamDBreaker, DeuteriumTank, 10.0e6, 1.0e5, 0.3)
	links.append(NeutralBeamC)
	links.append(NeutralBeamD)
	NeutralBeamCController = PIDController.new(NeutralBeamC, "demand", NeutralBeamC, "powerMW", 10.0, 0, 0, 0)
	NeutralBeamDController = PIDController.new(NeutralBeamD, "demand", NeutralBeamD, "powerMW", 10.0, 0, 0, 0)
	links.append(NeutralBeamCController)
	links.append(NeutralBeamDController)
	TerraTokamak.beams.append(NeutralBeamC)
	TerraTokamak.beams.append(NeutralBeamD)
	
	# Gas Puffing
	GasPuffingABreaker = Breaker.new(BusA, null, false)
	GasPuffingBBreaker = Breaker.new(BusB, null, false)
	GasPuffingAValve = MotorOperatedValve.new(GasPuffingABreaker, 0.01, false) # piezoelectric valve
	GasPuffingBValve = MotorOperatedValve.new(GasPuffingBBreaker, 0.01, false) # piezoelectric valve
	GasPuffingAValve.close()
	GasPuffingBValve.close()
	var GasPuffingALink = Link.new(DeuteriumTank, TerraTokamak, 0.000025)
	var GasPuffingBLink = Link.new(DeuteriumTank, TerraTokamak, 0.000025)
	GasPuffingALink.gates.append(GasPuffingAValve)
	GasPuffingBLink.gates.append(GasPuffingBValve)
	links.append(GasPuffingALink)
	links.append(GasPuffingBLink)
	links.append(GasPuffingAValve)
	links.append(GasPuffingBValve)
	GasPuffingAController = PIDController.new(GasPuffingAValve, "demand", TerraTokamak, "neScaled", 1, 0.5, 0, 0)
	GasPuffingBController = PIDController.new(GasPuffingBValve, "demand", TerraTokamak, "neScaled", 1, 0.5, 0, 0)
	GasPuffingAController.setAuto()
	GasPuffingBController.setAuto()
	links.append(GasPuffingAController)
	links.append(GasPuffingBController)
	
	# Roughing Pump Vacuums
	P_200Breaker = Breaker.new(BusC, null, false)
	P_201Breaker = Breaker.new(BusC, null, false)
	P_202Breaker = Breaker.new(BusD, null, false)
	P_203Breaker = Breaker.new(BusD, null, false)
	P_200 = Pump.new(TerraTokamak, TGSAtmosphere, 30.0, P_200Breaker, 0.0, 20.0, 1.0e4)
	P_200.ratedRpm = 1750
	P_201 = Pump.new(TerraTokamak, TGSAtmosphere, 30.0, P_201Breaker, 0.0, 20.0, 1.0e4)
	P_201.ratedRpm = 1750
	P_202 = Pump.new(TerraTokamak, TGSAtmosphere, 30.0, P_202Breaker, 0.0, 20.0, 1.0e4)
	P_202.ratedRpm = 3500
	P_203 = Pump.new(TerraTokamak, TGSAtmosphere, 30.0, P_203Breaker, 0.0, 20.0, 1.0e4)
	P_203.ratedRpm = 3500
	links.append(P_200)
	links.append(P_201)
	links.append(P_202)
	links.append(P_203)
	
	V_200Breaker = Breaker.new(BusC, null, false)
	V_201Breaker = Breaker.new(BusC, null, false)
	V_202Breaker = Breaker.new(BusD, null, false)
	V_203Breaker = Breaker.new(BusD, null, false)
	V_204Breaker = Breaker.new(BusC, null, false)
	V_205Breaker = Breaker.new(BusD, null, false)
	
	V_200 = MotorOperatedValve.new(V_200Breaker)
	links.append(V_200)
	P_200.gates.append(V_200)
	V_201 = MotorOperatedValve.new(V_201Breaker)
	links.append(V_201)
	P_201.gates.append(V_201)
	V_202 = MotorOperatedValve.new(V_202Breaker)
	links.append(V_202)
	P_202.gates.append(V_202)
	V_203 = MotorOperatedValve.new(V_203Breaker)
	links.append(V_203)
	P_203.gates.append(V_203)
	
	# Turbo Molecular Pump Vacuums
	P_204Breaker = Breaker.new(BusC, null, false)
	P_205Breaker = Breaker.new(BusD, null, false)
	P_204 = Pump.new(TerraTokamak, TGSAtmosphere, 1.0, P_204Breaker, 0.0, 100.0, 1.0e10)
	P_204.ratedRpm = 27000
	P_205 = Pump.new(TerraTokamak, TGSAtmosphere, 1.0, P_205Breaker, 0.0, 100.0, 1.0e10)
	P_205.ratedRpm = 24000
	links.append(P_204)
	links.append(P_205)
	
	V_204 = MotorOperatedValve.new(V_204Breaker)
	links.append(V_204)
	P_204.gates.append(V_204)
	V_205 = MotorOperatedValve.new(V_205Breaker)
	links.append(V_205)
	P_205.gates.append(V_205)
	
	V_206Breaker = Breaker.new(BusC, null, true)
	V_206 = MotorOperatedValve.new(V_206Breaker)
	V_206.close()
	links.append(V_206)
	P_204.gates.append(V_206)
	C_206 = PIDController.new(V_206, "demand", TerraTokamak, "pressureMPa", 20.0, -1.0, -0.01, 0.0)
	links.append(C_206)
	V_207Breaker = Breaker.new(BusD, null, true)
	V_207 = MotorOperatedValve.new(V_207Breaker)
	V_207.close()
	links.append(V_207)
	P_205.gates.append(V_207)
	C_207 = PIDController.new(V_207, "demand", TerraTokamak, "pressureMPa", 20.0, -1.0, -0.01, 0.0)
	links.append(C_207)
	
	# Primary and Secondary loop systems written by claude from my process diagram
	# (Too may stacked systems, hard to order in code)
	# Primary Loop Systems
	PrimaryHeatLoop = PrimaryLoop.new(5, Units.CtoK(AMBIENT_TEMPERATURE), 15.6e6, 100.0, {Common.Materials.H2O: 99820.0})
	PrimaryHeatLoop.source = TerraTokamak
	PrimaryHeatLoop.heatProp = "pBlanket"
	PrimaryHeatLoop.vessel_cap = 3.0e8

	PreheatingHeatLoop = PrimaryLoop.new(5, Units.CtoK(AMBIENT_TEMPERATURE), 15.6e6, 22.0, {Common.Materials.H2O: 21960.0})
	PreheatingHeatLoop.source = TerraTokamak
	PreheatingHeatLoop.heatProp = "pExhaust"
	PreheatingHeatLoop.vessel_cap = 1.0e8

	# Primary loop pumps, one per bus on each loop. Their rpm scales the heat exchangers below
	RCPABreaker = Breaker.new(BusA, null, false)
	RCPBBreaker = Breaker.new(BusB, null, false)
	ReactorCoolantPumpA = Pump.new(PrimaryHeatLoop, PrimaryHeatLoop, 1.0, RCPABreaker, 100.0)
	ReactorCoolantPumpA.ratedRpm = 1185
	ReactorCoolantPumpA.ratedKw = 4000.0
	ReactorCoolantPumpA.coastDown = 0.04
	ReactorCoolantPumpB = Pump.new(PrimaryHeatLoop, PrimaryHeatLoop, 1.0, RCPBBreaker, 100.0)
	ReactorCoolantPumpB.ratedRpm = 1185
	ReactorCoolantPumpB.ratedKw = 4000.0
	ReactorCoolantPumpB.coastDown = 0.04
	links.append(ReactorCoolantPumpA)
	links.append(ReactorCoolantPumpB)

	DPHABreaker = Breaker.new(BusA, null, false)
	DPHBBreaker = Breaker.new(BusB, null, false)
	DivertorPreheatPumpA = Pump.new(PreheatingHeatLoop, PreheatingHeatLoop, 1.0, DPHABreaker, 100.0)
	DivertorPreheatPumpA.ratedRpm = 1780
	DivertorPreheatPumpA.ratedKw = 1000.0
	DivertorPreheatPumpA.coastDown = 0.04
	DivertorPreheatPumpB = Pump.new(PreheatingHeatLoop, PreheatingHeatLoop, 1.0, DPHBBreaker, 100.0)
	DivertorPreheatPumpB.ratedRpm = 1780
	DivertorPreheatPumpB.ratedKw = 1000.0
	DivertorPreheatPumpB.coastDown = 0.04
	links.append(DivertorPreheatPumpA)
	links.append(DivertorPreheatPumpB)

	# Secondary Loop Systems
	# Nodes (placeholder sizes, all full of water)
	TerraLake = Lake.new()
	CondCircPumpABreaker = Breaker.new(BusA, null, true)
	CondCircPumpBBreaker = Breaker.new(BusB, null, false)
	CondenserCW = GenericContainer.new(1.0, TerraLake.getTemperature(), 75.0, {Common.Materials.H2O: 74865.0})
	CondCircPumpA = Pump.new(TerraLake, CondenserCW, 6000.0, CondCircPumpABreaker, 12.0)
	CondCircPumpA.ratedRpm = 356
	CondCircPumpA.coefficient = 1600.0
	CondCircPumpA.ratedKw = 750.0
	CondCircPumpA.rpm = CondCircPumpA.ratedRpm # the plant starts with its circ pump already running
	CondCircPumpB = Pump.new(TerraLake, CondenserCW, 6000.0, CondCircPumpBBreaker, 12.0)
	CondCircPumpB.ratedRpm = 356
	CondCircPumpB.coefficient = 1600.0
	CondCircPumpB.ratedKw = 750.0
	var CWReturn = Link.new(CondenserCW, TerraLake, 10600.0)
	CWReturn.coefficient = 10600.0
	MainCondenser = Condenser.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 100.0, {Common.Materials.H2O: 59892.0}, CondenserCW, 3.0e7)
	LowPressureFeedwater = GenericContainer.new(0, Units.CtoK(AMBIENT_TEMPERATURE), 20.0, {Common.Materials.H2O: 11978.0})
	HighPressureFeedwater = GenericContainer.new(8, Units.CtoK(AMBIENT_TEMPERATURE), 20.0, {Common.Materials.H2O: 0.4 * 20.0 * 998.2}) # starts at 1.2 m of its 3 m # above SGSecondary so the feed Link has head
	CST.height = 12.0 # m, 1100 m3 tank
	LowPressureFeedwater.height = 3.0 # m, 20 m3 tanks
	HighPressureFeedwater.height = 3.0
	MainSteam = SteamHeader.new(5, Units.CtoK(AMBIENT_TEMPERATURE), 8.0e6, 200.0)
	SGSecondary = SteamGenerator.new(5, Units.CtoK(AMBIENT_TEMPERATURE), MainSteam, 80.0, {Common.Materials.H2O: 10.5 / 20.0 * 80.0 * 998.2}) # starts at 10.5 m of its 20 m

	MainCondenser.pumps = [CondCircPumpA, CondCircPumpB]
	links.append(CondCircPumpA)
	links.append(CondCircPumpB)
	links.append(MainCondenser)
	links.append(CWReturn)
	
	# Water path: Condenser -> LP feedwater -> HP feedwater -> SG
	CondensatePumpABreaker = Breaker.new(BusA, null, false)
	CondensatePumpBBreaker = Breaker.new(BusB, null, false)
	CondensatePumpA = Pump.new(MainCondenser, LowPressureFeedwater, 150.0, CondensatePumpABreaker, 60.0)
	CondensatePumpA.ratedRpm = 1185
	CondensatePumpA.coefficient = 20.0
	CondensatePumpB = Pump.new(MainCondenser, LowPressureFeedwater, 150.0, CondensatePumpBBreaker, 60.0)
	CondensatePumpB.ratedRpm = 1185
	CondensatePumpB.coefficient = 20.0
	FeedwaterPumpABreaker = Breaker.new(BusA, null, false)
	FeedwaterPumpBBreaker = Breaker.new(BusB, null, false)
	FeedwaterPumpA = Pump.new(LowPressureFeedwater, HighPressureFeedwater, 150.0, FeedwaterPumpABreaker, 60.0)
	FeedwaterPumpA.ratedRpm = 5100
	FeedwaterPumpA.coefficient = 20.0
	FeedwaterPumpB = Pump.new(LowPressureFeedwater, HighPressureFeedwater, 150.0, FeedwaterPumpBBreaker, 60.0)
	FeedwaterPumpB.ratedRpm = 5100
	FeedwaterPumpB.coefficient = 20.0
	var FeedwaterLink = Link.new(HighPressureFeedwater, SGSecondary, 250.0) # feed valve and level control later
	FeedwaterLink.coefficient = 150.0
	# The HP feedwater heater heats the water in this tank, and a heat exchanger does nothing with an empty side. The tank used to be
	# drained dry by this gravity line, so the divertor preheat loop had no sink. Keep 40% of the tank as hold-up.
	FeedwaterLink.keep_mass = 0.4 * HighPressureFeedwater.volume * Common.Info[Common.Materials.H2O].Density
	links.append(CondensatePumpA)
	links.append(CondensatePumpB)
	links.append(FeedwaterPumpA)
	links.append(FeedwaterPumpB)
	links.append(FeedwaterLink)

	# Feed control valve CV-704 sits on the feedwater pump discharge, upstream of the HP heater (see the P&ID).
	# MotorOperatedValve(supply, full stroke s): close() commands it open, open() commands it shut. All start shut.
	var V704Supply = Breaker.new(BusA, null, true)
	V704 = MotorOperatedValve.new(V704Supply, 12.0, true)
	V704.close() # commanded open; the level controller (C-704) sets how far
	FeedwaterPumpA.gates.append(V704)
	FeedwaterPumpB.gates.append(V704)
	links.append(V704)

	# Auxiliary feedwater: two small motor-driven pumps take suction on the condensate storage tank and
	# discharge through V-700 into the HP heater inlet, downstream of CV-704 (so it bypasses the feed control valve).
	AuxFeedwaterPumpABreaker = Breaker.new(BusA, null, false)
	AuxFeedwaterPumpBBreaker = Breaker.new(BusB, null, false)
	AuxFeedwaterPumpA = Pump.new(CST, HighPressureFeedwater, 30.0, AuxFeedwaterPumpABreaker, 60.0)
	AuxFeedwaterPumpA.ratedRpm = 3560
	AuxFeedwaterPumpA.ratedKw = 150.0
	AuxFeedwaterPumpA.coefficient = 10.0
	AuxFeedwaterPumpB = Pump.new(CST, HighPressureFeedwater, 30.0, AuxFeedwaterPumpBBreaker, 60.0)
	AuxFeedwaterPumpB.ratedRpm = 3560
	AuxFeedwaterPumpB.ratedKw = 150.0
	AuxFeedwaterPumpB.coefficient = 10.0
	var V700Supply = Breaker.new(BusB, null, true)
	V700 = MotorOperatedValve.new(V700Supply, 20.0, true)
	AuxFeedwaterPumpA.gates.append(V700)
	AuxFeedwaterPumpB.gates.append(V700)
	links.append(V700)
	links.append(AuxFeedwaterPumpA)
	links.append(AuxFeedwaterPumpB)

	var V701Supply = Breaker.new(BusB, null, true)
	V701 = MotorOperatedValve.new(V701Supply, 20.0, true)
	var V703Supply = Breaker.new(BusA, null, true)
	V703 = MotorOperatedValve.new(V703Supply, 12.0, true)
	var StartupFeedLink = Link.new(LowPressureFeedwater, SGSecondary, 40.0)
	StartupFeedLink.coefficient = 6.0 # ~40 kg/s at 40+ m of head
	StartupFeedLink.head_override = func():
		var pumpHead = 0.0
		for pump in [CondensatePumpA, CondensatePumpB]:
			pumpHead = maxf(pumpHead, pump.rated_head_m * pow(pump.rpm / pump.ratedRpm, 2))
		return pumpHead - (SGSecondary.elevation - LowPressureFeedwater.elevation) - SGSecondary.getPressure() / 9806.65 # m of water
	StartupFeedLink.gates.append(V701)
	StartupFeedLink.gates.append(V703)
	links.append(V701)
	links.append(V703)
	links.append(StartupFeedLink)
	V703.close() # commanded open; the level controller (C-703) sets how far

	V704Controller = PIDController.new(V704, "demand", SGSecondary, "levelM", 1.0, 0.6, 0.004, 0.0)
	V704Controller.setpoint = SG_LEVEL_SETPOINT
	V703Controller = PIDController.new(V703, "demand", SGSecondary, "levelM", 1.0, 1.0, 0.002, 0.0)
	V703Controller.setpoint = SG_LEVEL_SETPOINT
	links.append(V704Controller)
	links.append(V703Controller)

	# V-705 condensate reject to the CST: a line off the condensate pump discharge (the LP feedwater tank) back to the storage
	# tank. It is pressure driven by the condensate pumps (about 60 m at rated speed, less the water column in the CST) and sized
	# for about 30 kg/s, a tenth of the condensate flow at 220 MW (a reject takes water out of the steam cycle, so it is small). Level controller C-705 opens it when the CST is below normal.
	var V705Supply = Breaker.new(BusA, null, true)
	V705 = MotorOperatedValve.new(V705Supply, 12.0, true)
	V705.close() # commanded open; the level controller (C-705) sets how far
	var V705Link = Link.new(LowPressureFeedwater, CST, 30.0)
	V705Link.coefficient = 4.2 # about 30 kg/s at 50 m of head
	V705Link.keep_mass = 0.3 * LowPressureFeedwater.volume * Common.Info[Common.Materials.H2O].Density # the feedwater heaters need the tank wet
	V705Link.head_override = func():
		var pumpHead = 0.0
		for pump in [CondensatePumpA, CondensatePumpB]:
			pumpHead = maxf(pumpHead, pump.rated_head_m * pow(pump.rpm / pump.ratedRpm, 2))
		return pumpHead - (CST.elevation - LowPressureFeedwater.elevation) - CST.getLevel()
	V705Link.gates.append(V705)
	links.append(V705)
	links.append(V705Link)
	V705Controller = PIDController.new(V705, "demand", CST, "getLevel", 1.0, 2.0, 0.0005, 0.0)
	V705Controller.setpoint = CST_LEVEL_SETPOINT
	links.append(V705Controller)

	# Heat path: each exchanger joins two containers
	SG = HeatExchanger.new(PrimaryHeatLoop, SGSecondary, 1.5e7)
	# Failure: SG rapid disassembly. A plain leak, not driven by pressure or head: while the failure is on it drains
	# max_flow_kgs (set in the physics step) for as long as the SG has water in it.
	SteamGeneratorLeakLink = Link.new(SGSecondary, TerraLake, 0.0)
	SteamGeneratorLeakLink.coefficient = 1.0e6
	SteamGeneratorLeakLink.head_override = func(): return 1.0
	SG.pumps = [ReactorCoolantPumpA, ReactorCoolantPumpB]
	HighPressureFeedwaterHeater = HeatExchanger.new(PreheatingHeatLoop, HighPressureFeedwater, 2.5e6)
	HighPressureFeedwaterHeater.pumps = [DivertorPreheatPumpA, DivertorPreheatPumpB]
	# LowPressureFeedwaterHeater waits for the turbine: its hot side is bled steam, not a container
	links.append(SG)
	links.append(SGSecondary)
	links.append(SteamGeneratorLeakLink)
	links.append(MainSteam)
	links.append(HighPressureFeedwaterHeater)
	
	# Turbine Systems
	BusN = Bus.new(25000, 60, true)
	BusN.setEnergized(false)
	BusN.voltage = 0.0
	
	K20 = Breaker.new(BusA, null, true)
	
	GeneratorSyncBreaker = Breaker.new(BusN, null, false)
	GeneratorSyncBreaker.loads.append(func(): return MainTurbine.getKw())
	TurbineStopValveBreaker = Breaker.new(BusB, null, false)
	TurbineControlValveBreaker = Breaker.new(BusB, null, false)
	TurbineStopValve = MotorOperatedValve.new(TurbineStopValveBreaker, 5.0)
	TurbineControlValve = MotorOperatedValve.new(TurbineControlValveBreaker, 7.0) # FSAR 10.2.1: 7s full stroke
	var TurbineLink = Link.new(MainSteam, MainCondenser, 300.0)
	TurbineLink.coefficient = 300.0 / sqrt(7.9e6)
	TurbineLink.gates.append(TurbineStopValve)
	TurbineLink.gates.append(TurbineControlValve)
	MainTurbine = TurbineGenerator.new(MainSteam, TurbineLink, K20)
	TurbineController = PIDController.new(TurbineControlValve, "demand", MainTurbine, "governorPv", 1, 0.05, 0.0, 0.0) # PV and setpoint in MW
	MainTurbine.grid = Grid
	MainTurbine.bus = BusN
	MainTurbine.stopValve = TurbineStopValve
	MainTurbine.controlValve = TurbineControlValve
	MainTurbine.controlController = TurbineController
	links.append(Grid) # grid phase
	links.append(BusN)
	links.append(TurbineStopValve)
	links.append(TurbineControlValve)
	links.append(TurbineLink)
	links.append(MainTurbine) # supervises the controllers, so before them
	links.append(TurbineController)
	
	var BypassLinkA = Link.new(MainSteam, MainCondenser, 90.0)
	var BypassLinkB = Link.new(MainSteam, MainCondenser, 90.0)
	var BypassLinkC = Link.new(MainSteam, MainCondenser, 90.0)
	var BypassLinkD = Link.new(MainSteam, MainCondenser, 90.0)
	BypassLinkA.coefficient = 60.0 / sqrt(7.9e6)
	BypassLinkB.coefficient = 60.0 / sqrt(7.9e6)
	BypassLinkC.coefficient = 60.0 / sqrt(7.9e6)
	BypassLinkD.coefficient = 60.0 / sqrt(7.9e6)
	# split across both buses so losing one leaves two of the four bypass valves working: A and C on Bus A, B and D on Bus B
	BPVA = MotorOperatedValve.new(Breaker.new(BusA, null, true), 1.5, true)
	BPVA.close()
	BPVB = MotorOperatedValve.new(Breaker.new(BusB, null, true), 1.5, true)
	BPVB.close()
	BPVC = MotorOperatedValve.new(Breaker.new(BusA, null, true), 1.5, true)
	BPVC.close()
	BPVD = MotorOperatedValve.new(Breaker.new(BusB, null, true), 1.5, true)
	BPVD.close()
	BPVAController = PIDController.new(BPVA, "demand", MainSteam, "pressureMPa", 1.0, -4.0, -0.1, 0)
	BPVBController = PIDController.new(BPVB, "demand", MainSteam, "pressureMPa", 1.0, -4.0, -0.1, 0)
	BPVCController = PIDController.new(BPVC, "demand", MainSteam, "pressureMPa", 1.0, -4.0, -0.1, 0)
	BPVDController = PIDController.new(BPVD, "demand", MainSteam, "pressureMPa", 1.0, -4.0, -0.1, 0)
	links.append(BPVA)
	links.append(BPVAController)
	BypassLinkA.gates.append(BPVA)
	links.append(BPVB)
	links.append(BPVBController)
	BypassLinkB.gates.append(BPVB)
	links.append(BPVC)
	links.append(BPVCController)
	BypassLinkC.gates.append(BPVC)
	links.append(BPVD)
	links.append(BPVDController)
	BypassLinkD.gates.append(BPVD)
	links.append(BypassLinkA)
	links.append(BypassLinkB)
	links.append(BypassLinkC)
	links.append(BypassLinkD)
	# V-702 drains the steam generator (liquid) to the condenser hotwell, for a flooded SG. It is a plain on/off MOV with
	# no controller. Sized just under what both condensate pumps can take away (2 x 150 kg/s) so the hotwell is not swamped.
	var V702Supply = Breaker.new(BusA, null, true)
	V702 = MotorOperatedValve.new(V702Supply, 15.0, true)
	var V702Link = Link.new(SGSecondary, MainCondenser, 270.0)
	V702Link.coefficient = 270.0 / sqrt(SGSecondary.elevation - MainCondenser.elevation) # gravity head, SG is above the condenser
	V702Link.gates.append(V702)
	links.append(V702)
	links.append(V702Link)
	# Steam generator relief valves V-720..725: spring valves on the main steam header that vent to atmosphere. Staggered
	# lift pressures so they open one after another as the header climbs; each passes 60 kg/s fully open. V-722 and
	# V-724 are the ADS pair, they lift first and the operator can also force any of them open with its switch.
	var reliefSetpoints = {"V720": 8.5e6, "V721": 8.6e6, "V722": 8.4e6, "V723": 8.7e6, "V724": 8.45e6, "V725": 8.8e6}
	var reliefBus = {"V720": BusA, "V722": BusA, "V723": BusA, "V721": BusB, "V724": BusB, "V725": BusB} # manual-lift solenoids
	for tag in reliefSetpoints:
		var rv = ReliefValve.new(MainSteam, reliefSetpoints[tag], 1.0, Breaker.new(reliefBus[tag], null, true))
		var rl = Link.new(MainSteam, TGSAtmosphere, 60.0)
		rl.coefficient = 60.0 / sqrt(reliefSetpoints[tag] - 101325.0)
		rl.gates.append(rv)
		rv.link = rl
		set(tag, rv)
		links.append(rv)
		links.append(rl)
	BPVAController.setAuto()
	BPVAController.setDemand(6.50)
	BPVBController.setAuto()
	BPVBController.setDemand(6.50)
	BPVCController.setAuto()
	BPVCController.setDemand(6.50)
	BPVDController.setAuto()
	BPVDController.setDemand(6.50)
	
	TurbineStopButton = Breaker.new(BusB, null, false)
	Turbine500Button = Breaker.new(BusB, null, false)
	Turbine1000Button = Breaker.new(BusB, null, false)
	Turbine1500Button = Breaker.new(BusB, null, false)
	Turbine1800Button = Breaker.new(BusB, null, false)
	TurbineResetButton = Breaker.new(BusB, null, false)
	TurbineTripButton = Breaker.new(BusB, null, false)
	TurbineSpeedRaiseButton = Breaker.new(BusB, null, false)
	TurbineSpeedLowerButton = Breaker.new(BusB, null, false)
	
	SynchroscopeBreaker = Breaker.new(BusB, null, false)
	
	RGAIsolValveBreaker = Breaker.new(BusA, null, true)
	RGAIsolValve = MotorOperatedValve.new(RGAIsolValveBreaker, 10.0, true)
	FilamentBreaker = Breaker.new(BusA, null, true)
	RGA = ResidualGasAnalyzer.new(TerraTokamak, FilamentBreaker)
	RGA.gates.append(RGAIsolValve)
	links.append(RGAIsolValve)
	VesselBreak = Link.new(TGSAtmosphere, TerraTokamak, 0.0)
	links.append(VesselBreak)
	RGAPanRightBreaker = Breaker.new(BusA, null, false)
	RGAPanLeftBreaker = Breaker.new (BusA, null, false)
	RGARunButton = Breaker.new(BusA, null, true)
	RGAHoldButton = Breaker.new(BusA, null, false)
	RGATrendRunButton = Breaker.new(BusA, null, true)
	RGATrendHoldButton = Breaker.new(BusA, null, false)
	RGAMassGraphUpdateBreaker = Breaker.new(BusA, null, false)
	
	RGAMassCursorEnableBreaker = Breaker.new(BusA, null, false)
	RGAMassCursorLeftBreaker = Breaker.new(BusA, null, false)
	RGAMassCursorRightBreaker = Breaker.new(BusA, null, false)
	
	print("Ready")
	print(TerraTokamak.MajorRadius)
	print(TerraTokamak.MinorRadius)
	print(TerraTokamak.AspectRatio)
	print(TerraTokamak.Elongation)

func _physics_process(dt):
	if multiplayer.is_server(): # offline, host and dedicated simulate; clients mirror (see PlantSync)
		onSingleplayerPhysicsProcess(dt)
	else:
		TerraTokamak.updateShader() # plasma visual follows the replicated state

const ALLOWED_SET = ["closed", "demand", "out", "setpoint", "pressDir", "holdDir", "down", "armed"]
const ALLOWED_CALL = ["setManual", "setAuto", "setDemand", "open", "close", "annAck", "annReset"]

const ALLOWED_SIGNALS = ["reset_a", "reset_b"]

func _apply(tag, verb, args, sender := 1):
	if verb == "emit": # Plant's own signals (RPS resets), not objects in the registry
		if tag in ALLOWED_SIGNALS:
			emit_signal(tag)
		return
	if verb == "down" and args.size() == 1 and typeof(args[0]) == TYPE_BOOL and tag.ends_with(".btn") and tag.length() < 160:
		_relayBtn(tag, args[0], sender) # before the lookup: a dedicated server has no button nodes but must still pass the click on
	var obj = registry.get(tag)
	if obj == null:
		return
	for a in args:
		if typeof(a) == TYPE_FLOAT and not is_finite(a):
			return
	if verb in ALLOWED_SET and args.size() > 0:
		obj.set(verb, args[0])
	elif verb in ALLOWED_CALL and obj.has_method(verb):
		obj.callv(verb, args)

func command(tag, prop, val = []):
	if multiplayer.is_server():
		_apply(tag, prop, val)
	else:
		_rpcCommand.rpc_id(1, tag, prop, val)

# Button nodes are not part of the replicated plant state, so a press (and with it the click sound and the pushed-in cap)
# is forwarded to every other player here. The sender already played it locally.
func _relayBtn(tag, down: bool, sender: int) -> void:
	if not multiplayer.is_server():
		return
	for id in multiplayer.get_peers():
		if id != sender:
			_rpcBtn.rpc_id(id, tag, down)

@rpc("authority", "call_remote", "reliable")
func _rpcBtn(tag, down) -> void:
	if typeof(tag) != TYPE_STRING or typeof(down) != TYPE_BOOL:
		return
	var obj = registry.get(tag)
	if obj != null and tag.ends_with(".btn"):
		obj.set("down", down)

const CMD_RATE = 120 # per peer per second
var _cmdBucket = {}

@rpc("any_peer", "call_remote", "reliable")
func _rpcCommand(tag, prop, val) -> void:
	if not multiplayer.is_server():
		return
	var sender = multiplayer.get_remote_sender_id()
	var now = Time.get_ticks_msec() / 1000.0
	var b = _cmdBucket.get(sender, [CMD_RATE, now])
	b[0] = minf(CMD_RATE, b[0] + (now - b[1]) * CMD_RATE)
	b[1] = now
	_cmdBucket[sender] = b
	if b[0] < 1.0:
		return
	b[0] -= 1.0
	if typeof(tag) != TYPE_STRING or typeof(prop) != TYPE_STRING or typeof(val) != TYPE_ARRAY or val.size() > 4:
		return
	for a in val:
		if not (typeof(a) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING]):
			return
	_apply(tag, prop, val, sender)

func onSingleplayerPhysicsProcess(dt) -> void:
	if Accel32x.isClosed():
		dt = dt * 32
		
	if Accel64x.isClosed():
		dt = dt * 64
		
	if GridBO.isClosed():
		Grid.setEnergized(false)
	else:
		Grid.setEnergized(true)
		
	if ICMODE1.isClosed():
		ICMODE1.open()
		ICMode1.apply(self)
	for link in links:
		link.step(dt)
	
	# Failures. Run after the links so the forced state is what the next tick sees.
	if GasPuffingStuckOpen.isClosed():
		# the valve sticks fully open whatever the controller, the command or its power supply say
		GasPuffingAValve.demand = 1.0
		GasPuffingAValve.position = 1.0
	
	if FeedwaterPumpsRapidDisassembly.isClosed():
		FeedwaterPumpsRapidDisassemblyTimer += dt
		if FeedwaterPumpsRapidDisassemblyTimer < 5.0:
			# violent shaking for 5 s, then both are seized
			if FeedwaterPumpA.energized():
				FeedwaterPumpA.rpm = randf() * FeedwaterPumpA.ratedRpm
			if FeedwaterPumpB.energized():
				FeedwaterPumpB.rpm = randf() * FeedwaterPumpB.ratedRpm
		else:
			FeedwaterPumpA.rpm = 0.0
			FeedwaterPumpB.rpm = 0.0
	else:
		FeedwaterPumpsRapidDisassemblyTimer = 0.0
	
	if SteamGeneratorRapidDisassembly.isClosed():
		SteamGeneratorLeakLink.max_flow_kgs = 100.0 # VERY big
	else:
		SteamGeneratorLeakLink.max_flow_kgs = 0.0
	
	if VacuumBreak.isClosed():
		VacuumBreakLink.max_flow_kgs = 0.001 # Atom sized leak
	else:
		VacuumBreakLink.max_flow_kgs = 0.0
	
	# Interlocks and Inhibits
	# Central Solenoid
	CSRate = abs(CSMagnet.current - LastCSCurr) / max(dt, 0.0001)
	LastCSCurr = CSMagnet.current
	
	if CSDischargeButton.isClosed() and CSMagnet.current <= -9990.0 and TFMagnet.getFieldT() >= 6.0 and TerraTokamak.getPressure() < 0.05 and CSRate < 5.0:
		# bumpless hand-off from the manual CS output to the plasma current controller
		IpController.out = CSMagnetController.out
		IpController._i = CSMagnetController.out
		IpController.setpoint = IP_FLATTOP_SP
		IpController.auto = true
		CSDischargeButton.open()
	elif CSPrechargeButton.isClosed() and TerraTokamak.plasmaCurrent <= 0.0 and CSRate < 5.0:
		IpController.auto = false
		CSMagnetController.setDemand(-10000)
		CSPrechargeButton.open()
	if not IpController.auto:
		IpController.out = CSMagnetController.out # track the manual output so the hand-off is bumpless

	# Turbo Molecular Pumps
	var tmpP = TerraTokamak.getPressure()
	if P_204Breaker.isClosed() and (tmpP > 50.0 or (P_204.rpm < 1.0 and tmpP > 15.0)):
		P_204Breaker.open()
	if P_205Breaker.isClosed() and (tmpP > 50.0 or (P_205.rpm < 1.0 and tmpP > 15.0)):
		P_205Breaker.open()
	
	# Neutral Beams
	var rcpok = max(ReactorCoolantPumpA.getRpm(), ReactorCoolantPumpB.getRpm()) > 0.9 * ReactorCoolantPumpA.getRatedRpm()
	var dphok = max(DivertorPreheatPumpA.getRpm(), DivertorPreheatPumpB.getRpm()) > 0.9 * DivertorPreheatPumpB.getRatedRpm()
	if not (rcpok and dphok):
		if NeutralBeamCBreaker.isClosed():
			NeutralBeamCBreaker.open()
		if NeutralBeamDBreaker.isClosed():
			NeutralBeamDBreaker.open()
	
	# Turbine
	# speed select: latching square buttons act as a radio group, the lit one is the current target.
	# 1800 stays lit across the trim band so trimming for sync doesn't drop the lamp.
	var speedButtons = [TurbineStopButton, Turbine500Button, Turbine1000Button, Turbine1500Button, Turbine1800Button]
	var speedValues = [0.0, 500.0, 1000.0, 1500.0, MainTurbine.getRatedRpm()]
	for i in range(speedButtons.size()):
		if speedButtons[i].isClosed() and not speedLamps[i]:
			MainTurbine.commandSpeed(speedValues[i]) # ignored while synchronized, the lamps just snap back
	for i in range(speedButtons.size()):
		var lit = absf(MainTurbine.speedTarget - speedValues[i]) < 0.5
		if i == 4:
			lit = MainTurbine.speedTarget >= 0.95 * speedValues[4]
		speedLamps[i] = lit
		if lit:
			speedButtons[i].close()
		else:
			speedButtons[i].open()
	if TurbineTripButton.isClosed():
		TurbineTripButton.open()
		MainTurbine.trip()
	if TurbineResetButton.isClosed():
		TurbineResetButton.open()
		MainTurbine.reset()
	if TurbineSpeedRaiseButton.isClosed():
		TurbineSpeedRaiseButton.open()
		MainTurbine.commandTrim(TRIM_RPM)
	if TurbineSpeedLowerButton.isClosed():
		TurbineSpeedLowerButton.open()
		MainTurbine.commandTrim(-TRIM_RPM)
	if GeneratorSyncBreaker.isClosed() and not MainTurbine.updateBreaker(true, dt):
		GeneratorSyncBreaker.open()
	elif GeneratorSyncBreaker.isOpen():
		MainTurbine.updateBreaker(false, dt)
	
	if RGAPanRightBreaker.isClosed():
		RGAPanRightBreaker.open()
		RGA.Offset = clampi(RGA.Offset + 1, 0, 40)
	if RGAPanLeftBreaker.isClosed():
		RGAPanLeftBreaker.open()
		RGA.Offset = clampi(RGA.Offset - 1, 0, 40)
	if RGAMassCursorLeftBreaker.isClosed():
		RGAMassCursorLeftBreaker.open()
		RGA.Cursor = clampi(RGA.Cursor - 1, 1, 100)
	if RGAMassCursorRightBreaker.isClosed():
		RGAMassCursorRightBreaker.open()
		RGA.Cursor = clampi(RGA.Cursor + 1, 1, 100)
	
	if RGAHoldButton.isClosed() and not RGA.hold:
		RGA.hold = true
	elif RGARunButton.isClosed() and RGA.hold:
		RGA.hold = false
	if RGA.hold:
		RGARunButton.open()
		RGAHoldButton.close()
	else:
		RGARunButton.close()
		RGAHoldButton.open()
	if RGATrendHoldButton.isClosed() and not RGA.trendHold:
		RGA.trendHold = true
	elif RGATrendRunButton.isClosed() and RGA.trendHold:
		RGA.trendHold = false
	if RGA.trendHold:
		RGATrendRunButton.open()
		RGATrendHoldButton.close()
	else:
		RGATrendRunButton.close()
		RGATrendHoldButton.open()
	
	# Stepping
	Annunciators.step(dt)
	RPS.step(dt)
	BananaBlender.step(dt)
	PulpStill.step(dt)
	SeparatorGirdlerSeparator.step(dt)
	D2Electrolyser.step(dt)
	TFMagnet.step(dt)
	EFMagnet.step(dt)
	CSMagnet.step(dt)
	VSMagnet.step(dt)
	TerraTokamak.step(dt)
	PrimaryHeatLoop.step(dt)
	PreheatingHeatLoop.step(dt)
	RGA.step(dt)
