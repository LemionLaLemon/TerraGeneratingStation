class_name TurbineGenerator
extends RefCounted

# Modelled on the Columbia DEH (FSAR 7.7.1.5 / 10.2.2):
#  Mode 1  latch (tripped, valves shut)
#  Mode 2  speed control: stop valve open, governor valve ramps the rotor
#  Mode 3  load control once the generator breaker is closed on the grid
# OPC closes the governor at 103% and releases below 101%, overspeed trip before 111%.
# No bypass valves here; steam the turbine will not take is somebody else's problem.

const RATED_RPM = 1800.0 # we love 60hz
const RAMP_MAX_RPM_S = 15.0 # original ramp rate
const RAMP_MIN_RPM_S = 2.0
const RAMP_EASE = 0.3 # 1/s, ramp rate = distance to target * this, within the limits above
const OPC_FRAC = 1.03
const OPC_RESET_FRAC = 1.01
const TRIP_FRAC = 1.10
const P_REF = 8.0e6
const DH_RATED = 1100.0e3 # J/kg, roughly the isentropic drop from ~7 MPa to condenser
const EFF = 0.9
const LOSS_RATED = 0.005
const H = 4.0
const SYNC_PHASE = 0.10 # 6 deg
const SYNC_SLIP_HZ = 0.15
const PULLOUT = 2.5
const INITIAL_LOAD_MW = 10.0
const MOTORING_TRIP_S = 3.0
const EXCITE_FRAC = 0.95
const GEN_KV = 25000.0

var steam
var steamLink
var ratedPower
var grid # Bus the generator will be paralleled to
var bus # generator terminal Bus
var stopValve # MotorOperatedValve (throttle)
var controlValve # MotorOperatedValve (governor)
var controlController # PIDController on controlValve

var speedRef: float = 0.0
var speedTarget: float = 0.0
var pMech: float = 0.0
var rpm: float = 0.0
var tripped: bool = true
var opc: bool = false
var excited: bool = false

var generatorPhase: float = 0.0
var gridPhase: float = 0.0
var deltPhase: float = 0.0
var slipHz: float = 0.0
var loadNoise: float = 0.0

var synchronized: bool = false
var pElec: float = 0.0
var governorPv: float = 0.0
var governorRef: float = 0.0
var motoringT: float = 0.0
var tripReason: String = ""

var reversePowerRelay 
const MOISTURE_LOSS = 1.5 # fractional power lost per unit moisture fraction (wet steam erodes and drags the blades)
const WET_TRIP_MOISTURE = 0.15 # moisture fraction that shakes the turbine
const WET_TRIP_TIME = 5.0 # s above that before it trips on vibration
var wetTime: float = 0.0

var _lastPidMode: int = 0

const SPEED_KI = 0.02 # integral in speed mode, clears the offset left by the bumpless transfer
var KI_LOAD = 0.003 # integral in load mode, per MW of error per second (0.0001 took ~20 min to close a 10 MW gap)
const MODE_LOAD = 2
const MODE_GOV_SPEED = 3

func _init(Steam, SteamLink, ReversePowerRelay, RatedPower = 220.0e6):
	steam = Steam
	steamLink = SteamLink
	reversePowerRelay = ReversePowerRelay
	ratedPower = RatedPower

func trip(reason = "MANUAL"):
	if tripped:
		return
	tripped = true
	tripReason = reason
	speedTarget = 0.0
	opc = false
	_slamValves()

func commandSpeed(target: float):
	if synchronized:
		return
	speedTarget = clamp(target, 0.0, RATED_RPM)

func reset():
	if tripped and not synchronized and _controlPowerOk():
		tripped = false
		tripReason = ""
		reversePowerRelay.close()

func canSync():
	return not tripped and excited and grid != null and grid.energized() and absf(slipHz) < SYNC_SLIP_HZ and absf(deltPhase) < SYNC_PHASE

func commandTrim(delta):
	if synchronized:
		return
	if speedTarget >= 0.95 * RATED_RPM:
		speedTarget = clamp(speedTarget + delta, 0.95 * RATED_RPM, 1.05 * RATED_RPM)

# Called every tick with the state of the generator breaker. Returns whether it should stay closed.
func updateBreaker(closed: bool, dt: float) -> bool:
	if closed and not synchronized:
		# closing: only good inside the sync window, otherwise the generator takes a hit and trips
		if canSync():
			synchronized = true
			motoringT = 0.0
		else:
			trip("OUT OF SYNC")
			return false
	elif not closed and synchronized:
		synchronized = false # breaker opened by the operator or protection: load rejection
	elif closed and synchronized:
		if grid == null or not grid.energized():
			synchronized = false
			return false
		if pElec < -0.5 * _pLoss():
			motoringT += dt
			reversePowerRelay.open()
			if motoringT >= MOTORING_TRIP_S:
				synchronized = false
				trip("REVERSE POWER")
				return false
		else:
			motoringT = 0.0
			reversePowerRelay.close()
	return closed

func getMode():
	if tripped:
		return 1
	return 3 if synchronized else 2

func getPhase():
	return rad_to_deg(deltPhase)

func getRpm():
	return rpm

func getRpmTarget():
	return speedTarget

func getRatedRpm():
	return RATED_RPM

func getTripped():
	return tripped

func getMw():
	return pElec / 1.0e6

func getKw():
	return pElec / 1.0e3

func getVoltage():
	return GEN_KV * rpm / RATED_RPM if excited else 0.0

func _pLoss():
	var w = rpm / RATED_RPM
	return LOSS_RATED * ratedPower * w * w * w

func getSynced():
	return synchronized

func _controlPowerOk():
	return stopValve == null or stopValve.energized()

func _slamValves():
	# trip header depressurises, valves shut in 0.15s which is one tick to us
	for v in [stopValve, controlValve]:
		if v != null:
			v.position = 0.0
	if controlController != null:
		controlController.out = 0.0
		controlController._i = 0.0

func _supervise(_dt):
	# loss of DEH control power trips the turbine, valves fail shut
	if not tripped and not _controlPowerOk():
		trip("LOSS OF DEH POWER")
	if tripped:
		_lastPidMode = 0
		return
	if rpm >= TRIP_FRAC * RATED_RPM:
		trip("OVERSPEED")
		_lastPidMode = 0
		return
	if not opc and rpm >= OPC_FRAC * RATED_RPM:
		opc = true
		controlValve.position = 0.0
	elif opc and rpm < OPC_RESET_FRAC * RATED_RPM:
		opc = false
	# The operator owns the valve handles and the controller AUTO/MAN. We only supply the
	# setpoint, and slam the governor shut on OPC.
	var mode = MODE_LOAD if synchronized else MODE_GOV_SPEED
	if mode != _lastPidMode:
		# bumpless transfer: controller picks up from where the valve already is
		_lastPidMode = mode
		controlController.out = controlValve.position
		controlController._i = controlValve.position
		if mode == MODE_LOAD:
			controlController.setpoint = INITIAL_LOAD_MW
	if mode == MODE_GOV_SPEED:
		controlController.setpoint = governorRef
	if opc:
		controlValve.position = 0.0
	controlController.ki = KI_LOAD if mode == MODE_LOAD else SPEED_KI

func step(dt):
	if dt <= 0.0:
		return
	var gridLive = grid != null and grid.energized()
	var fGrid = grid.getFrequency() if gridLive else 0.0
	gridPhase = grid.getPhase() if gridLive else 0.0

	if tripped:
		speedRef = rpm
		_slamValves()
	else:
		# fast ramp, easing off near the target so the rotor doesn't coast past it (valve stroke is 7s)
		var rate = clampf(absf(speedTarget - speedRef) * RAMP_EASE, RAMP_MIN_RPM_S, RAMP_MAX_RPM_S)
		speedRef = move_toward(speedRef, speedTarget, rate * dt)
	var pFactor = 0.8 + 0.2 * clamp(steam.getPressure() / P_REF, 0.0, 1.2) # enthalpy drop only weakly depends on inlet pressure
	# steam torque is greatest when the rotor is slow and falls off as blade speed rises, so a
	# stopped rotor still gets pushed and power (torque * speed) goes to zero at standstill
	var wBlade = clamp(rpm / RATED_RPM, 0.0, 1.0)
	var moisture = clampf(steam.moisture, 0.0, 1.0) if "moisture" in steam else 0.0
	var pSteam = steamLink.flow_kgs * DH_RATED * EFF * pFactor * (1.0 - MOISTURE_LOSS * moisture)
	pMech = pSteam * wBlade * (2.0 - wBlade)
	var pLoss = _pLoss()
	if synchronized:
		rpm = RATED_RPM * fGrid / 60.0
		
		loadNoise += -loadNoise * dt / 5.0 + 0.5e6 * sqrt(2.0 * dt / 5.0) * randfn(0.0, 1.0)
		pElec = pMech - pLoss + loadNoise
		governorPv = pElec / 1.0e6 # MW
	else:
		pElec = 0.0
		var w = rpm / RATED_RPM
		w += (pSteam * (2.0 - wBlade) - pLoss / max(w, 0.05)) / (2.0 * H * ratedPower) * dt
		rpm = max(w, 0.0) * RATED_RPM
		# no MW yet, so the controller scale reads speed as a fraction of rated MW
		governorPv = rpm / RATED_RPM * ratedPower / 1.0e6
		governorRef = speedRef / RATED_RPM * ratedPower / 1.0e6
	if Common.FAILURES_ENABLED and not tripped and moisture > WET_TRIP_MOISTURE:
		wetTime += dt
		if wetTime > WET_TRIP_TIME:
			trip("HIGH VIBRATION (WET STEAM)")
	else:
		wetTime = max(wetTime - dt, 0.0)
	_supervise(dt)

	# generator terminal: AVR flashes the field near rated speed
	excited = not tripped and rpm >= EXCITE_FRAC * RATED_RPM
	var fGen = rpm / 30.0
	if synchronized:
		var delta = asin(clamp(pElec / (PULLOUT * ratedPower), 0.0, 0.95))
		generatorPhase = fposmod(gridPhase + delta, TAU)
	else:
		generatorPhase = fposmod(generatorPhase + TAU * fGen * dt, TAU)
	deltPhase = wrapf(generatorPhase - gridPhase, -PI, PI)
	slipHz = fGen - fGrid
	if bus != null:
		bus.autoPhase = false
		bus.phase = generatorPhase
		bus.frequency = fGen
		bus.voltage = GEN_KV if synchronized else getVoltage()
		bus.setEnergized(excited or synchronized)
