@tool
extends Node3D

var maxNeedleAngle: float = -51.2 # deg
var minNeedleAngle: float = 0.0 # deg

var tickBase = 144
var tickStart = 983
var tickEnd = 38
var majorLen = 35
var minorLen = 25
var majorWidth = 6
var minorWidth = 3

var posTickBase = 144
var posTickStart = 983 # y of the scale's minimum (0, or -100 on a bipolar controller)
var posTickEnd = 38 # y of 100
var posMajorStep = 20.0
var posMinorDivisions = 4
# A controller whose minimum is below zero (e.g. the central solenoid, -10 kA..+10 kA) has a bipolar output, so its
# position scale reads -100..100 instead of 0..100.
var posBipolarMajorStep = 50.0
var posBipolarMinorDivisions = 5

# Scale and label textures are the same for most controllers (every POSITION label, every 0..100 position scale, units shared by
# several controllers). Instead of keeping five SubViewports (render targets) alive per controller, each distinct one is rendered
# once, copied to an ImageTexture and shared; the viewports are then freed. Not done in the editor or on a headless server.
static var bake: bool = true
static var _texCache: Dictionary = {} # key -> ImageTexture
static var _pending: Dictionary = {} # key -> Array of Callables waiting for the first instance to finish rendering
var _skipViews: Array = [] # views that are baked or taken from the cache, so they need no render

var fontSize = 36
var tickFontSize = 22

var controller: PIDController
var actShown: float = NAN
var demShown: float = NAN
var response: float = 4.0 # response time

# Buttons
@onready var raise = $RAISE
@onready var lower = $LOWER
@onready var auto = $AUTO
@onready var man = $MAN
var normalY = 0.024
var pressedY = 0.02
var restY = {}
var pressTweens = {}
var raiseHeld: bool = false
var lowerHeld: bool = false
var modeShown = null
@export var rate: float = 0.1

var holdShown: int = 0

var setpoint: float = 50.0:
	set(v):
		setpoint = clamp(v, minValue, maxValue)
		setDemand(setpoint)

@export var controllerName: String = ""
@export var minValue: float = 0.0:
	set(v):
		minValue = v
		refreshViews()
@export var maxValue: float = 100.0:
	set(v):
		maxValue = v
		refreshViews()
@export var majorStep: float = 30.0:
	set(v):
		majorStep = v
		refreshViews()
@export var minorDivisions: int = 5:
	set(v):
		minorDivisions = v
		refreshViews()
@export var unit: String = "mPaA":
	set(v):
		unit = v
		refreshViews()
@export var previewActual: float = 10.0:
	set(v):
		previewActual = v
		setActual(v)
@export var equipmentTag: String = ""
@export_multiline var description: String = ""

@onready var demNeedle = $DEMNEEDLE
@onready var actNeedle = $ACTNEEDLE
@onready var posNeedle = $POSNEEDLE
@onready var scaleView = $ScaleView
@onready var posScaleView = $PosScaleView
@onready var demUnitView = $DemUnitView
@onready var actUnitView = $ActUnitView
@onready var posUnitView = $PosUnitView
@onready var actGauge = $ACTGAUGE
@onready var demGauge = $DEMGAUGE
@onready var posGauge = $POSGAUGE
@onready var ticks = $ScaleView/Ticks
@onready var posTicks = $PosScaleView/Ticks
@onready var demUnitLabel = $DemUnitView/Label
@onready var actUnitLabel = $ActUnitView/Label

func _ready():
	if not Engine.is_editor_hint():
		controller = Plant.get(controllerName)
		if controller == null:
			push_error("Controller na kaput")
		_setupButton(raise, _onRaise)
		_setupButton(lower, _onLower)
		_setupButton(auto, _onAuto)
		_setupButton(man, _onMan)
		controller.demandMin = minValue
		controller.demandMax = maxValue
		controller.holdRate = rate
	ticks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not ticks.draw.is_connected(drawTicks):
		ticks.draw.connect(drawTicks)
	posTicks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not posTicks.draw.is_connected(drawPosTicks):
		posTicks.draw.connect(drawPosTicks)
	demUnitLabel.add_theme_font_size_override("font_size", fontSize)
	actUnitLabel.add_theme_font_size_override("font_size", fontSize)
	var bakeKeys = _claimTextures() if _shouldBake() else {}
	refreshViews()
	setDemand(setpoint)
	setActual(previewActual)
	if not bakeKeys.is_empty():
		_bakeTextures(bakeKeys)

func _process(dt):
	if Engine.is_editor_hint() or controller == null:
		return
	if controller.isAuto() != modeShown:
		modeShown = controller.isAuto()
		_pressButton(auto, modeShown)
		_pressButton(man, not modeShown)
	if controller.holdDir != holdShown:
		holdShown = controller.holdDir
		_pressButton(raise, holdShown == 1)
		_pressButton(lower, holdShown == -1)
	var a = controller.getActual()
	actShown = a if is_nan(actShown) else lerp(actShown, float(a), 1.0 - exp(-response * dt))
	setActual(actShown)
	var d = controller.getDemand()
	demShown = d if is_nan(demShown) else lerp(demShown, float(d), 1.0 - exp(-response * dt))
	setDemand(demShown)
	setPos(controller.out)

func _sendHold():
	Plant.command(controllerName, "holdDir", [int(raiseHeld) - int(lowerHeld)])

func _onRaise(_camera, event, _pos, _normal, _shape_idx):
	if _isLeftPress(event):
		raiseHeld = true
		_sendHold()

func _onLower(_camera, event, _pos, _normal, _shape_idx):
	if _isLeftPress(event):
		lowerHeld = true
		_sendHold()

func _input(event):
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if raiseHeld or lowerHeld:
			raiseHeld = false
			lowerHeld = false
			_sendHold()

func _setupButton(btn, handler):
	restY[btn] = btn.position.y
	var body = btn.get_node("StaticBody3D")
	body.input_ray_pickable = true
	body.mouse_entered.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND))
	body.mouse_exited.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	body.input_event.connect(handler)

func _pressButton(btn, down):
	if pressTweens.get(btn):
		pressTweens[btn].kill()
	var target = restY[btn] - (normalY - pressedY) if down else restY[btn]
	pressTweens[btn] = create_tween()
	pressTweens[btn].tween_property(btn, "position:y", target, 0.06)

func _isLeftPress(event):
	return event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT

func _onAuto(_camera, event, _pos, _normal, _shape_idx):
	if _isLeftPress(event) and controller:
		Plant.command(controllerName, "setAuto")

func _onMan(_camera, event, _pos, _normal, _shape_idx):
	if _isLeftPress(event) and controller:
		Plant.command(controllerName, "setManual")

func valueToY(v):
	return tickStart - (tickStart - tickEnd) * (v - minValue) / (maxValue - minValue)

func labelText(v):
	if absf(v - round(v)) < 0.0001:
		return "%d" % int(round(v))
	return Common.sig(v, 4)

func needleAngle(v):
	var f = clamp((v - minValue) / (maxValue - minValue), 0.0, 1.0)
	return lerp(minNeedleAngle, maxNeedleAngle, f)

func setDemand(v):
	if not is_node_ready():
		return
	demNeedle.rotation_degrees.x = needleAngle(v)

func isBipolar() -> bool:
	return minValue < 0.0

func setPos(v):
	# v is the controller's output: 0..1 (the scale reads v * 100), or -1..1 (scale -100..100) on a bipolar controller
	if not is_node_ready():
		return
	var f = (clamp(v, -1.0, 1.0) + 1.0) / 2.0 if isBipolar() else clamp(v, 0.0, 1.0)
	posNeedle.rotation_degrees.x = lerp(minNeedleAngle, maxNeedleAngle, f)

func setActual(v):
	if not is_node_ready():
		return
	actNeedle.rotation_degrees.x = needleAngle(v)

func verticalText(s: String) -> String:
	var chars := PackedStringArray()
	for c in s:
		if c == "_":
			chars.append("")
		elif c != " ":
			chars.append(c)
	return "\n".join(chars)

func refreshViews():
	if not is_node_ready():
		return
	demUnitLabel.text = verticalText(unit + "_DEM")
	actUnitLabel.text = verticalText(unit + "_ACT")
	ticks.queue_redraw()
	posTicks.queue_redraw()
	await get_tree().process_frame
	for v in [scaleView, posScaleView, demUnitView, actUnitView, posUnitView]:
		if is_instance_valid(v) and not v in _skipViews:
			v.render_target_update_mode = SubViewport.UPDATE_ONCE

func drawTicks():
	var font = ticks.get_theme_default_font()
	if maxValue <= minValue or majorStep <= 0.0 or minorDivisions < 1:
		return
	var minorStep = majorStep / minorDivisions
	var count = int(floor((maxValue - minValue) / minorStep + 0.0001))
	for i in range(count + 1):
		var v = minValue + minorStep * i
		var y = valueToY(v)
		if i % minorDivisions == 0:
			ticks.draw_line(Vector2(tickBase - majorLen, y), Vector2(tickBase, y), Color.BLACK, majorWidth)
			var text = labelText(v)
			var w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize).x
			var h = font.get_ascent(tickFontSize) - font.get_descent(tickFontSize)
			ticks.draw_string(font, Vector2(tickBase - majorLen - 6 - w, (y + h / 2) + 8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, Color.BLACK)
		else:
			ticks.draw_line(Vector2(tickBase - minorLen, y), Vector2(tickBase, y), Color.BLACK, minorWidth)

func drawPosTicks():
	var font = posTicks.get_theme_default_font()
	var lo = -100.0 if isBipolar() else 0.0
	var majorStep = posBipolarMajorStep if isBipolar() else posMajorStep
	var divisions = posBipolarMinorDivisions if isBipolar() else posMinorDivisions
	var minorStep = majorStep / divisions
	var count = int(floor((100.0 - lo) / minorStep + 0.0001))
	for i in range(count + 1):
		var v = lo + minorStep * i
		var y = posTickStart - (posTickStart - posTickEnd) * (v - lo) / (100.0 - lo)
		if i % divisions == 0:
			posTicks.draw_line(Vector2(posTickBase - majorLen, y), Vector2(posTickBase, y), Color.BLACK, majorWidth)
			var text = "%d" % int(round(v))
			var w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize).x
			var h = font.get_ascent(tickFontSize) - font.get_descent(tickFontSize)
			posTicks.draw_set_transform(Vector2(posTickBase - majorLen - 6 - w / 2.0, y), -PI / 2.0, Vector2.ONE)
			posTicks.draw_string(font, Vector2(-w / 2.0, h / 2 + 8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, Color.BLACK)
			posTicks.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			posTicks.draw_line(Vector2(posTickBase - minorLen, y), Vector2(posTickBase, y), Color.BLACK, minorWidth)


# ---- shared textures ----

func _shouldBake() -> bool:
	return bake and not Engine.is_editor_hint() and DisplayServer.get_name() != "headless"

# [view, its material slots] for the five views; materials are per instance (resource_local_to_scene)
func _viewSlots() -> Dictionary:
	var scaleKey = "S|%s|%s|%s|%d" % [minValue, maxValue, majorStep, minorDivisions]
	return {
		scaleKey: [scaleView, [[actGauge, 1], [demGauge, 1]]],
		"PS|%s" % isBipolar(): [posScaleView, [[posGauge, 1]]],
		"U|%s_DEM" % unit: [demUnitView, [[demGauge, 2]]],
		"U|%s_ACT" % unit: [actUnitView, [[actGauge, 2]]],
		"PU": [posUnitView, [[posGauge, 2]]],
	}

func _applyTexture(slots: Array, tex: Texture2D) -> void:
	for sl in slots:
		var mat = sl[0].get_surface_override_material(sl[1])
		if mat is StandardMaterial3D:
			mat.albedo_texture = tex

# Takes cached textures straight away, queues behind another instance that is already rendering the same one, and returns
# the views this instance has to render itself (key -> view).
func _claimTextures() -> Dictionary:
	var mine := {}
	var slots = _viewSlots()
	for key in slots:
		var view: SubViewport = slots[key][0]
		var mats: Array = slots[key][1]
		if _texCache.has(key):
			_applyTexture(mats, _texCache[key])
		elif _pending.has(key):
			_pending[key].append(func(t): _applyTexture(mats, t))
		else:
			_pending[key] = [func(t): _applyTexture(mats, t)]
			mine[key] = view
			continue
		_skipViews.append(view)
		view.queue_free()
	return mine

func _bakeTextures(mine: Dictionary) -> void:
	var tree = get_tree()
	await tree.process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for key in mine:
		var view: SubViewport = mine[key]
		var img: Image = view.get_texture().get_image()
		var tex = ImageTexture.create_from_image(img)
		_texCache[key] = tex
		for cb in _pending[key]:
			cb.call(tex)
		_pending.erase(key)
		_skipViews.append(view)
		view.queue_free()
