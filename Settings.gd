extends Node
signal setting_changed

const SETTINGS_PATH = "user://settings.cfg"
var config: ConfigFile = ConfigFile.new()

var hover_descriptions: bool = true

func _ready() -> void:
	load_settings()
	setting_changed.connect(set_some_settings)
	set_some_settings()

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
		save_setting("Controls", "Highlight", true)
		save_setting("Controls", "Tooltip", hover_descriptions)
		return

func get_setting(section: String, key: String, default = null):
	return config.get_value(section, key, default)

func set_some_settings():
	get_viewport().msaa_3d = get_setting("Graphics", "MSAA")
	for action in (config.get_section_keys("Binds") if config.has_section("Binds") else PackedStringArray()):
		if not InputMap.has_action(action):
			config.erase_section_key("Binds", action)
			continue
		var d = config.get_value("Binds", action)
		if d.get("type") == "key" and d.get("code", 0) == 0:
			config.erase_section_key("Binds", action)
			continue
		InputMap.action_erase_events(action)
		InputMap.action_add_event(action, dict_to_event(d))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(get_setting("Sound", "Master", 100.0), 0.0001) / 100.0))
	AudioServer.set_bus_volume_db(1, linear_to_db(maxf(get_setting("Sound", "Annunciators", 100.0), 0.0001) / 100.0))
	AudioServer.set_bus_volume_db(2, linear_to_db(maxf(get_setting("Sound", "Controls", 100.0), 0.0001) / 100.0))

func event_to_dict(e: InputEvent) -> Dictionary:
	if e is InputEventKey:
		return {"type": "key", "code": e.physical_keycode if e.physical_keycode != 0 else e.keycode}
	return {"type": "mouse", "button": e.button_index}

func dict_to_event(d: Dictionary) -> InputEvent:
	if d.type == "key":
		var k = InputEventKey.new()
		k.physical_keycode = d.code
		return k
	var m = InputEventMouseButton.new()
	m.button_index = d.button
	return m
