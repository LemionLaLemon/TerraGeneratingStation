class_name PIDController
extends RefCounted

var kp: float = 1.0
var ki: float = 0.1
var kd: float = 1.0
var auto: bool = false
var setpoint: float = 0.0
var manual_out: float = 0.0
var out: float = 0.0
var _i: float = 0.0
var _prev: float = 0.0
var controlEquipment
var controlProperty
var controllingEquipment
var controllingProperty
var multiply

# AUTO on a panel controller can mean "hand off to another, hidden controller" (the central solenoid's panel controller hands
# off to the plasma current controller). The panel controller itself then stays in manual and just applies its tracked output.
# Objects are not replicated; the client builds the same wiring in setupPlant.
var handoffTarget: PIDController = null

# Animation replication to other clients
var holdDir: int = 0
var demandMin: float = 0.0
var demandMax: float = 100.0
var holdRate: float = 0.1

func _init(ControlEquipment, ControlProperty, ControllingEquipment, ControllingProperty, Multiply = 1, P = 1.0, I = 0.1, D = 1.0):
	controlEquipment = ControlEquipment
	controlProperty = ControlProperty
	controllingEquipment = ControllingEquipment
	controllingProperty = ControllingProperty
	multiply = Multiply
	kp = P
	ki = I
	kd = D

func setAuto(Bool = true):
	if handoffTarget != null:
		if Bool and not handoffTarget.auto:
			# bumpless: hold the process value where it is, from the output we are applying now
			handoffTarget.setpoint = maxf(handoffTarget.getActual(), 0.0)
			handoffTarget.out = out
			handoffTarget._i = out
			handoffTarget._prev = handoffTarget.getActual()
		handoffTarget.auto = Bool
		holdDir = 0
		return
	auto = Bool

func setManual():
	if handoffTarget != null:
		handoffTarget.auto = false
	auto = false

# what the panel shows as AUTO
func isAuto() -> bool:
	if handoffTarget != null:
		return handoffTarget.auto
	return auto

func setDemand(v):
	if auto:
		setpoint = v
	else:
		out = clamp(v / multiply, -1.0, 1.0)

func getDemand():
	if handoffTarget != null:
		return out * multiply # the applied output, whichever controller is driving it
	return setpoint

func getActual():
	# a property, or the name of a method with no arguments (a tank's getLevel)
	if controllingEquipment is Object and controllingEquipment.has_method(controllingProperty):
		return controllingEquipment.call(controllingProperty)
	return controllingEquipment.get(controllingProperty)

func step(dt):
	if auto:
		# only the operator's raise/lower is limited to the panel range; setpoints the plant writes
		# itself (e.g. DEH speed trim, 1801 rpm = 220.1 MW) must not be clamped back every tick
		if holdDir != 0:
			setDemand(clamp(getDemand() + holdDir * holdRate * (demandMax - demandMin) * dt, demandMin, demandMax))
	else:
		# Manual raise/lower. Only the operator's hold is limited; an output the plant writes itself (the CS precharge writes -1,
		# and IpController tracks it) must not be clamped back to 0..1 every tick. A bipolar controller (demandMin < 0) allows -1..1.
		if holdDir != 0 and not (handoffTarget != null and handoffTarget.auto):
			var lo = -1.0 if demandMin < 0.0 else 0.0
			out = clamp(out + holdDir * holdRate * dt, lo, 1.0)
	var pv = getActual()
	if not auto:
		_i = out
		_prev = pv
		controlEquipment.set(controlProperty, out * multiply)
		return
	var e = setpoint - pv
	var d = (pv - _prev) / dt
	_prev = pv
	var u = kp * e + _i - kd*d
	out = clamp(u, -1.0, 1.0)
	if out == u:
		_i += ki * e * dt
	controlEquipment.set(controlProperty, out * multiply)
