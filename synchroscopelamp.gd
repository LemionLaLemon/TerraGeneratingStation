extends Node3D

const LIT = Color(1.0, 0.85, 0.2)
const MAX_ENERGY = 4.0

var mat: StandardMaterial3D
var off: Color

func _ready():
	mat = $Lamp.get_active_material(0).duplicate()
	$Lamp.set_surface_override_material(0, mat)
	off = mat.albedo_color
	mat.emission_enabled = true
	mat.emission = LIT

func _process(_delta):
	if not Plant.SynchroscopeBreaker.isClosed():
		mat.albedo_color = off.lerp(LIT, 0.0)
		mat.emission_energy_multiplier = 0
		return
	var t = Plant.MainTurbine
	var b = 0.0
	if not Plant.GeneratorSyncBreaker.isClosed():
		var w = clamp(t.rpm / t.RATED_RPM, 0.0, 1.0)
		b = sqrt(1.0 + w * w - 2.0 * w * cos(t.deltPhase)) / 2.0
	mat.albedo_color = off.lerp(LIT, b)
	mat.emission_energy_multiplier = b * MAX_ENERGY
