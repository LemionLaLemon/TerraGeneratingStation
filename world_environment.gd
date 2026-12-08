extends WorldEnvironment

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	Settings.setting_changed.connect(apply)

func apply():
	environment.ssao_enabled = Settings.get_setting("Graphics", "SSAO")
