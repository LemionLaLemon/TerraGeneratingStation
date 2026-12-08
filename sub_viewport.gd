extends SubViewport

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	Settings.setting_changed.connect(apply)

func apply():
	var plasma = Settings.get_setting("Graphics", "Plasma")
	disable_3d = not plasma
	render_target_update_mode = SubViewport.UPDATE_DISABLED if not plasma else SubViewport.UPDATE_WHEN_VISIBLE
