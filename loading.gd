extends CanvasLayer

signal finished # settled, START is available
signal game_started # menu is about to go away (hook for host/join etc.)

const GAME_SCENE := "res://scene.tscn"
const LOAD_SHARE := 0.4 # fraction of the bar given to the resource load

@export var bypass_loading: bool = false
@export var bar: ProgressBar
@export var label: Label
@export var hide_when_done: Control # optional: hidden on finish

@export var window: int = 20 # frames in the rolling median
@export var ready_ms: float = 50.0 # median under this = ready (100%)
@export var slow_ms: float = 150.0 # median at/over this = 0%
@export var hold_s: float = 0.25 # must stay ready this long
@export var min_show_s: float = 1.0
@export var timeout_s: float = 30.0 # give up and finish anyway

enum Phase { LOADING, BUILDING, SETTLING, READY, STARTED }

var game: Node
var progress: float = 0.0 # 0..1, never goes backwards
var _phase: Phase = Phase.LOADING
var _bypass: bool = false
var _frames: Array[float] = []
var _last_us: int
var _settle_start_us: int
var _held: float = 0.0

func _ready() -> void:
	if Net.dedicated: # headless server: no menu, no game scene, just the Plant autoload
		queue_free()
		return
	_bypass = bypass_loading and OS.is_debug_build()
	if _bypass:
		$ColorRect.hide()
		$MarginContainer.hide()
	if bar:
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.show_percentage = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var err := ResourceLoader.load_threaded_request(GAME_SCENE)
	if err != OK:
		_fail("Could not load %s (error %d)" % [GAME_SCENE, err])

func _process(_d: float) -> void:
	match _phase:
		Phase.LOADING:
			_process_loading()
		Phase.SETTLING:
			_process_settling()

func _process_loading() -> void:
	var p: Array = []
	match ResourceLoader.load_threaded_get_status(GAME_SCENE, p):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_set_progress(p[0] * LOAD_SHARE)
			_set_label("LOAD 'Plant Scene'...  %d%%" % int(progress * 100.0))
		ResourceLoader.THREAD_LOAD_LOADED:
			_phase = Phase.BUILDING
			_set_progress(LOAD_SHARE)
			_set_label("BUILD 'Plant Scene'...")
			_build_game()
		_:
			_fail("Failed to load %s" % GAME_SCENE)

func _build_game() -> void:
	await get_tree().process_frame # let the label draw before the instantiate hitch
	var packed := ResourceLoader.load_threaded_get(GAME_SCENE) as PackedScene
	game = packed.instantiate()
	game.set_meta("from_menu", true) # player.gd: menu owns the mouse, not the debug shortcut
	var root := get_tree().root
	root.add_child(game)
	root.move_child(game, get_index()) # keep this menu after the game so it sees input first
	get_tree().current_scene = game

	if _bypass:
		_start()
		return
	_phase = Phase.SETTLING
	_settle_start_us = Time.get_ticks_usec()
	_last_us = _settle_start_us
	_frames.clear()

func _process_settling() -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0
	var elapsed := (now - _settle_start_us) / 1.0e6
	_last_us = now

	_frames.append(ms)
	if _frames.size() > window:
		_frames.pop_front()
	if _frames.size() < window:
		return

	var s := _frames.duplicate()
	s.sort()
	var med: float = s[s.size() / 2]

	var p := inverse_lerp(log(slow_ms), log(ready_ms), log(maxf(med, 1.0)))
	_set_progress(lerpf(LOAD_SHARE, 1.0, clampf(p, 0.1, 0.99)))
	_set_label("AWAIT 'Plant Rendering' settle...  %d%%" % int(progress * 100.0))

	if med <= ready_ms and elapsed >= min_show_s:
		_held += ms / 1000.0
	else:
		_held = 0.0

	if _held >= hold_s or elapsed >= timeout_s:
		_finish()

func _set_progress(p: float) -> void:
	progress = maxf(progress, p)
	if bar:
		bar.value = lerpf(bar.value, progress, 0.2)

func _set_label(text: String) -> void:
	if label:
		label.text = text

func _fail(msg: String) -> void:
	push_error(msg)
	_phase = Phase.STARTED # stop processing; leave Quit/Settings usable
	_set_label(msg)

func _finish() -> void:
	_phase = Phase.READY
	progress = 1.0
	if bar:
		bar.value = 1.0
	if hide_when_done:
		hide_when_done.hide()
	$ColorRect/VBoxContainer/Start.disabled = false
	$ColorRect/VBoxContainer/Start.text = "START"
	finished.emit()

func _start() -> void:
	_phase = Phase.STARTED
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	game_started.emit()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	# Menu is up: the game's own Settings/Documentation hotkeys must not fire underneath.
	if event.is_action_pressed("Settings"):
		_toggle_settings()
	get_viewport().set_input_as_handled()

func _toggle_settings() -> void:
	%SettingsMenu.close() if %SettingsMenu.menu_open else %SettingsMenu.open()

func _on_start_pressed() -> void:
	if _phase == Phase.READY:
		_start()

func _on_settings_pressed() -> void:
	_toggle_settings()

func _on_quit_pressed() -> void:
	get_tree().quit()
