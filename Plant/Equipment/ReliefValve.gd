class_name ReliefValve
extends MotorOperatedValve

# A self-actuating spring relief valve. It pops open when the source pressure reaches `setpoint` and reseats once the
# pressure has fallen by `blowdown` (a fraction of the setpoint). The control-room switch is only a manual lift:
# close() (the switch's "on" side, see MotorOperatedValve) forces the valve open regardless of pressure, open() leaves it to the spring.
# The lift is a solenoid on a bus (`supply`): with the bus dead the switch does nothing, the spring still works.

var source
var setpoint: float # Pa
var lifted: bool = false
var blowdown: float = 0.05
var flowKgs: float = 0.0 # what is going through the valve, for its gauge (kg/s)
var link # the Link out of the source, set by the plant

func _init(Source, Setpoint, TravelTime = 1.0, Supply = null):
	super(Supply, TravelTime, false)
	source = Source
	setpoint = Setpoint

func energized(): # the solenoid's supply, the spring itself needs none
	return supply == null or supply.energized()

func isClosed(): # switch state: true = manual lift
	return commandOpen

func isOpen():
	return position > 0.0

func step(dt):
	var p = source.getPressure()
	if p >= setpoint:
		lifted = true
	elif p <= setpoint * (1.0 - blowdown):
		lifted = false
	var target = 1.0 if (lifted or (commandOpen and energized())) else 0.0
	position = move_toward(position, target, dt / travelTime)
	flowKgs = link.flow_kgs if link != null else 0.0

func getFlow():
	return flowKgs
