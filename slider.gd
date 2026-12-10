extends HSlider

@export var DETENT := 100.0
@export var DETENT_RANGE := 15.0

func _ready() -> void:
	value_changed.connect(_on_value_changed)

func _on_value_changed(v: float) -> void:
	if absf(v - DETENT) <= DETENT_RANGE and v != DETENT:
		set_value_no_signal(DETENT)
	$Label.text = "%d" % value
