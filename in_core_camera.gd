extends CSGBox3D

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	var dead = Plant.LossOfDigitalControls.isClosed()
	material.albedo_color = Color(0, 0, 0) if dead else Color(1, 1, 1)
