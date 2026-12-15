extends Node3D

@onready var rest = transform.basis

var shown: float = 0.0

func _process(dt):
	var t: TurbineGenerator = Plant.MainTurbine
	var target = t.deltPhase
	if not Plant.SynchroscopeBreaker.isClosed():
		target = 0.0
	if t.getSynced():
		target = 0.0
	if multiplayer.is_server():
		shown = target
	else:
		shown = lerp_angle(shown, target, 1.0 - exp(-25.0 * dt))
	transform.basis = rest * Basis(Vector3(0, 1, 0), -shown)
