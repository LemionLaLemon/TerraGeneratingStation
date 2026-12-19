extends ColorRect

@export var min_value: float = 1e-11
@export var max_value: float = 1e-5
@export var alarm_low: float = -INF
@export var alarm_high: float = INF
@export var normal_color: Color = Color("#00FF00")
@export var alarm_color: Color = Color("#FF0000")
@export var log_scale: bool = false

func set_value(value: float):
	var frac
	if log_scale:
		var lo = max(min_value, 1e-30)
		frac = clamp(inverse_lerp(log(lo), log(max_value), log(max(value, lo))), 0.0, 1.0)
	else:
		frac = clamp(inverse_lerp(min_value, max_value, value), 0.0, 1.0)
	scale.y = frac
	color = alarm_color if (value < alarm_low or value > alarm_high) else normal_color
