extends Node3D

@onready var rest = transform.basis

func _process(_delta):
	if not Plant.SynchroscopeBreaker.isClosed():
		transform.basis = rest * Basis(Vector3(0, 1, 0), 0)
		return
	var t = Plant.MainTurbine
	if t.rpm < 0.9 * t.RATED_RPM:
		return
	transform.basis = rest * Basis(Vector3(0, 1, 0), -t.deltPhase)
