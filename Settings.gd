extends Node

const SETTINGS_PATH = "user://settings.cfg"
var config = ConfigFile.new()

var hover_descriptions: bool = true

func _ready() -> void:
	load_settings()

func save_setting(section: String, key: String, value):
	config.set_value(section, key, value)
	config.save(SETTINGS_PATH)

func load_settings():
	var err = config.load(SETTINGS_PATH)
	if err != OK:
		save_setting("misc", "hover_descriptions", hover_descriptions)
		return
	
