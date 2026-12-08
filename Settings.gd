extends Node
signal setting_changed

const SETTINGS_PATH = "user://settings.cfg"
var config: ConfigFile = ConfigFile.new()

var hover_descriptions: bool = true

func _ready() -> void:
	load_settings()
	setting_changed.connect(set_some_settings)

func save_setting(section: String, key: String, value):
	config.set_value(section, key, value)
	config.save(SETTINGS_PATH)
	setting_changed.emit()

func load_settings():
	var err = config.load(SETTINGS_PATH)
	if err != OK:
		save_setting("Graphics", "MSAA", Viewport.MSAA_2X)
		save_setting("Graphics", "SSAO", true)
		save_setting("Graphics", "Plasma", true)
		save_setting("Control", "Highlight", true)
		save_setting("Control", "Tooltip", hover_descriptions)
		return

func get_setting(section: String, key: String):
	return config.get_value(section, key)

func set_some_settings():
	get_viewport().msaa_3d = get_setting("Graphics", "MSAA")
