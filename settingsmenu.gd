extends Control

var menu_open: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()

func open():
	show()
	menu_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close():
	save_all()
	hide()
	menu_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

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
	var HighlightSelected = $TabContainer/CONTROL/MarginContainer/Settings/Highlight/OptionButton.selected
	Settings.save_setting("Control", "Highlight", Bool_Options[HighlightSelected])
	
	var TooltipSelected = $TabContainer/CONTROL/MarginContainer/Settings/Tooltip/OptionButton.selected
	Settings.save_setting("Control", "Tooltip", Bool_Options[TooltipSelected])
