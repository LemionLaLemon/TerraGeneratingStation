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

var _session_ready: bool = false # joined + first snapshot, or hosting: safe to enter the game
var _entering: bool = false # session is open, waiting for the plant to finish loading
var _busy: bool = false # a host/join request is in flight
var _refresh_serial: int = 0 # latest session-list refresh wins
var listItemScene: PackedScene = preload("res://SessionListItem.tscn")
var VCR_OSD_MONO_1 = preload("res://external/VCR_OSD_MONO_1.001.ttf")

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
	Net.joined.connect(on_net_join_success)
	Net.join_failed.connect(on_net_join_fail)
	Net.state_synced.connect(on_net_first_snapshot)
	Net.left.connect(on_net_left)
	_setup_menus()

func _setup_menus() -> void:
	for edit: LineEdit in [%DisplayNameEdit, %HostDisplayNameEdit]:
		edit.max_length = Net.NAME_LEN
		edit.placeholder_text = "USERNAME"
		edit.text = Net.player_name if Net.has_player_name() else ""
	for edit: LineEdit in [%InteratomHostEdit, %P2PHostEdit]:
		edit.max_length = Net.NAME_LEN
		edit.placeholder_text = "SESSION NAME"
	%InteratomPlayers.min_value = Net.MIN_PLAYERS
	%InteratomPlayers.max_value = Net.MAX_PLAYERS_DEDICATED
	%InteratomPlayers.value = Net.MAX_PLAYERS_DEDICATED
	%P2PPlayers.min_value = Net.MIN_PLAYERS
	%P2PPlayers.max_value = Net.MAX_PLAYERS_P2P
	%P2PPlayers.value = 8
	%DisplayNameEdit.text_submitted.connect(func(_t): _on_set_name_pressed())
	%HostDisplayNameEdit.text_submitted.connect(func(_t): _on_host_set_name_pressed())
	%SessionCodeEdit.text_submitted.connect(func(_t): _on_code_join_pressed())
	%SessionCodeEdit.text_changed.connect(func(text: String):
		var caret: int = %SessionCodeEdit.caret_column
		%SessionCodeEdit.text = text.to_upper()
		%SessionCodeEdit.caret_column = caret)
	%InteratomHostButton.pressed.connect(host_a_dedicated_game)
	%P2PHostButton.pressed.connect(host_p2p_game)
	%P2PHostEdit.text_submitted.connect(func(_t): host_p2p_game())
	if OS.has_environment("TERRA_AUTOJOIN"): # diagnostics: skip the menu
		_join.call_deferred(OS.get_environment("TERRA_AUTOJOIN"))
	if OS.has_feature("web"):
		%P2PHostButton.get_parent().get_parent().visible = false # a browser cannot listen for players; dedicated games and joining work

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
	if _entering:
		_update_entering_alert()

func _update_entering_alert() -> void:
	Alert.alert("SESSION OPEN", "AWAIT PLANT LOAD %d%%." % int(progress * 100.0))

func _fail(msg: String) -> void:
	push_error(msg)
	_phase = Phase.STARTED # stop processing; leave Quit/Settings usable
	_set_label(msg)

func _try_enter():
	if _session_ready and _phase == Phase.READY:
		_start()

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
	_try_enter()

func _start() -> void:
	_phase = Phase.STARTED
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_entering = false
	Alert.close()
	game_started.emit()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	# Menu is up: the game's own Settings/Documentation hotkeys must not fire underneath.
	if event.is_action_pressed("Settings"): # Esc: close the topmost thing, only then fall through to settings
		_on_escape()
	get_viewport().set_input_as_handled()

func _on_escape() -> void:
	if Alert.is_open():
		Alert.dismiss()
	elif %SettingsMenu.menu_open:
		%SettingsMenu.close()
	elif %HostMenu.visible:
		%HostMenu.visible = false
	elif %JoinMenu.visible:
		%JoinMenu.visible = false
	else:
		%SettingsMenu.open()

func _toggle_settings() -> void:
	%SettingsMenu.close() if %SettingsMenu.menu_open else %SettingsMenu.open()

func _on_start_pressed() -> void:
	if _phase == Phase.READY:
		_start()

func _on_settings_pressed() -> void:
	_toggle_settings()

func _on_quit_pressed() -> void:
	get_tree().quit()

# ---------------------------------------------------------------- names

func _commit_name(edit: LineEdit) -> void:
	edit.text = Net.set_player_name(edit.text)
	# keep the two name boxes (join / host menus) in step
	%DisplayNameEdit.text = Net.player_name
	%HostDisplayNameEdit.text = Net.player_name

func _on_set_name_pressed() -> void:
	_commit_name(%DisplayNameEdit)

func _on_host_set_name_pressed() -> void:
	_commit_name(%HostDisplayNameEdit)

func _require_name() -> bool:
	if Net.has_player_name():
		return true
	Alert.alert("INVALID NAME", "YOU DO NOT HAVE A DISPLAY NAME, SET ONE FIRST.")
	return false

# ---------------------------------------------------------------- join

func _on_join_pressed() -> void:
	if Net.is_online():
		Net.leave()
	%JoinMenu.visible = true
	_refresh_sessions()

func _on_public_session_refresh_pressed() -> void:
	_refresh_sessions()

func _on_code_join_pressed() -> void:
	_join(%SessionCodeEdit.text)

func _refresh_sessions() -> void:
	_refresh_serial += 1
	var serial := _refresh_serial
	_set_sessions_message("LOADING PUBLIC SESSIONS")
	var d: Dictionary = await Net.list() # {protocol, servers:[{code,kind,name,players,max,ready,age}], ...}
	if serial != _refresh_serial:
		return # a newer refresh owns the list now
	if d.is_empty():
		_set_sessions_message("COULD NOT REACH THE LOBBY")
		return
	var servers: Array = d.get("servers", [])
	if servers.is_empty():
		_set_sessions_message("NO PUBLIC SESSIONS")
		return
	_clear_sessions()
	for server in servers:
		var item = listItemScene.instantiate()
		%SessionsList.add_child(item)
		item.setup(str(server.code), str(server.name), int(server.players), int(server.max))
		item.join_requested.connect(_join)

func _clear_sessions() -> void:
	for item in %SessionsList.get_children():
		item.queue_free()

func _set_sessions_message(text: String) -> void:
	_clear_sessions()
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", VCR_OSD_MONO_1)
	%SessionsList.add_child(l)

func _join(target: String) -> void:
	# The single entry point for joining (code box and list items). The result comes back through
	# on_net_join_success / on_net_join_fail, so there is nothing to alert here but "joining".
	if _busy or not _require_name():
		return
	_busy = true
	if Net.is_online():
		Net.leave()
	Alert.alert("JOINING", "ATTEMPTING TO JOIN SESSION...")
	await Net.join(target)
	_busy = false

func on_net_join_success() -> void:
	Alert.alert("JOIN SUCCESS", "AWAIT SESSION LOAD...")

func on_net_join_fail(reason: String) -> void:
	Alert.alert("JOIN FAIL", "REASON: " + reason.to_upper())

func on_net_first_snapshot() -> void:
	_session_ready = true
	_try_enter()

func on_net_left(_reason: String) -> void:
	_session_ready = false

# ---------------------------------------------------------------- host

func _on_host_pressed() -> void:
	if Net.is_online():
		Net.leave()
	%HostMenu.visible = true
	_refresh_dedicated_slots()

func _on_host_exit_pressed() -> void:
	%HostMenu.visible = false

func _refresh_dedicated_slots() -> void:
	_set_dedicated_enabled(false)
	%InteratomSlots.text = "LOADING..."
	var d: Dictionary = await Net.list()
	var free: int = d.get("dedicated_free", 0)
	_set_dedicated_enabled(free > 0)
	%InteratomSlots.text = "%d/%d AVAILABLE" % [free, d.get("dedicated_max", 0)] if not d.is_empty() else "OFFLINE"

func _set_dedicated_enabled(on: bool) -> void:
	%InteratomHostButton.disabled = not on
	%InteratomHostEdit.editable = on
	%InteratomPlayers.editable = on
	%InteratomPrivateCheckbox.disabled = not on

func _on_interatom_host_edit_text_submitted(_new_text: String) -> void:
	if not %InteratomHostButton.disabled:
		host_a_dedicated_game()

func host_a_dedicated_game() -> void:
	# VPS server: ask for a slot, then join it like any other session (entered on the first snapshot).
	if _busy or not _require_name():
		return
	_busy = true
	Alert.alert("HOSTING", "STARTING A DEDICATED SERVER...")
	var code: String = await Net.create_dedicated(%InteratomPrivateCheckbox.button_pressed, %InteratomHostEdit.text, int(%InteratomPlayers.value))
	if code == "":
		_busy = false
		Alert.alert("DEDICATED FAILURE", "COULD NOT START A SERVER: " + Net.last_error.to_upper())
		_refresh_dedicated_slots()
		return
	Alert.alert("JOINING", "ATTEMPTING TO JOIN SESSION...")
	await Net.join(code) # outcome alerts come from on_net_join_success / on_net_join_fail
	_busy = false

func host_p2p_game() -> void:
	# Peer-to-peer: this game is the server, others join through the VPS relay with the code.
	if _busy or not _require_name():
		return
	_busy = true
	Alert.alert("HOSTING", "OPENING SESSION...")
	var code: String = await Net.host(%P2PPrivateCheckbox.button_pressed, %P2PHostEdit.text, int(%P2PPlayers.value))
	_busy = false
	if code == "":
		Alert.alert("HOST FAILURE", "COULD NOT HOST: " + Net.last_error.to_upper())
		return
	Alert.alert("HOSTING", "SESSION CODE: %s\n\nSHARE IT WITH THE OTHER PLAYERS.\nCLOSE THIS ALERT TO ENTER." % code)
	await Alert.instance.closed
	_session_ready = true # the host simulates locally, so there is no snapshot to wait for
	if _phase < Phase.READY:
		_entering = true # the plant is still loading/settling: that is the wait, not other players
		_update_entering_alert()
	_try_enter()
