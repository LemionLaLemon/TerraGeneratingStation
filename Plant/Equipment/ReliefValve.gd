class_name ReliefValve
extends MotorOperatedValve

var source
var setpoint: float
var lifted: bool = false
var blowdown: float = 0.05

func _init(Source, Setpoint, TravelTime = 1.0):
	super(null, TravelTime, false)
	source = Source
	setpoint = Setpoint

func step(dt):
	if source.getPressure() >= setpoint:
		lifted = true
	elif source.getPressure() <= setpoint * (1.0 - blowdown):
		lifted = false
	position = move_toward(position, 1.0 if lifted else 0.0, dt / travelTime)
