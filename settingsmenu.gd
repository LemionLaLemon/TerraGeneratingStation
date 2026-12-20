extends Control

var menu_open: bool = false
var mouse_mode_before_open

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	$TabContainer/CONTROLS/MarginContainer/Settings/ZoomMode/OptionButton.selected = 1 if Settings.get_setting("Controls", "ToggleZoom", false) else 0
	# every tab with key binds: each row is named after its input action and holds a BindButton
	for tab in [$TabContainer/CONTROLS/MarginContainer/Settings, $TabContainer.get_node_or_null("CONTROLS (2)/MarginContainer/Settings")]:
		if tab != null:
			_setupBinds(tab)

func _setupBinds(container: Node) -> void:
	for row in container.get_children():
		var b = row.find_child("BindButton", true, false)
		if b == null:
			continue
		var action = row.name
		if b.default == null:
			var events = ProjectSettings.get_setting("input/" + action, {}).get("events", [])
			if events.size() > 0:
				b.default = events[0]
		var saved = Settings.get_setting("Binds", action, {})
		b.set_value(Settings.dict_to_event(saved) if not saved.is_empty() else b.default)
		b.value_changed.connect(func(e):
			Settings.save_setting("Binds", action, Settings.event_to_dict(e)))

func open():
	show()
	menu_open = true
	mouse_mode_before_open = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close():
	save_all()
	hide()
	menu_open = false
	Input.mouse_mode = mouse_mode_before_open

func _on_save_pressed():
	close()

func save_all() -> void:
	var Bool_Options = [false, true]
	# Graphics
	var MSAASelected = $TabContainer/GRAPHICS/MarginContainer/Settings/MSAA/OptionButton.selected
	var MSAA_Options = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
	Settings.save_setting("Graphics", "MSAA", MSAA_Options[MSAASelected])
	
	var SSAOSelected = $TabContainer/GRAPHICS/MarginContainer/Settings/SSAO/OptionButton.selected
	Settings.save_setting("Graphics", "SSAO", Bool_Options[SSAOSelected])
	
	var PlasmaSelected = $TabContainer/GRAPHICS/MarginContainer/Settings/PLASMA/OptionButton.selected
	Settings.save_setting("Graphics", "Plasma", Bool_Options[PlasmaSelected])
	
	# Control
	var HighlightSelected = $TabContainer/CONTROLS/MarginContainer/Settings/Highlight/OptionButton.selected
	Settings.save_setting("Controls", "Highlight", Bool_Options[HighlightSelected])
	
	var TooltipSelected = $TabContainer/CONTROLS/MarginContainer/Settings/Tooltip/OptionButton.selected
	Settings.save_setting("Controls", "Tooltip", Bool_Options[TooltipSelected])
	
	var ZoomToggleSelected = $TabContainer/CONTROLS/MarginContainer/Settings/ZoomMode/OptionButton.selected
	Settings.save_setting("Controls", "ToggleZoom", Bool_Options[ZoomToggleSelected])
	
	Settings.save_setting("Sound", "Master", $TabContainer/SOUND/MarginContainer/Settings/MasterVolume/HSlider.value)
	
	Settings.save_setting("Sound", "Annunciators", $TabContainer/SOUND/MarginContainer/Settings/AnnunciatorVolume/HSlider.value)
	
	Settings.save_setting("Sound", "Controls", $TabContainer/SOUND/MarginContainer/Settings/ControlsVolume/HSlider.value)
