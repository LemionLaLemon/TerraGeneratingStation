extends SubViewport
# The in-core camera screen. The throttling and what it draws live in fix_performance.gd.

var _throttle: FixPerformance.Throttle

func _ready() -> void:
	Settings.setting_changed.connect(apply)
	_throttle = FixPerformance.incore_camera(self)
	apply()

func apply():
	var plasma = Settings.get_setting("Graphics", "Plasma")
	disable_3d = not plasma
	_throttle.enabled = plasma
	if not plasma:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
