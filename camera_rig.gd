extends Node

# Panel-video camera rig + take recorder/replayer (see tools/take.sh).
#
#   1 wide   2 sync from the right   3 sync dead-on   4 MWe load   5 pushbuttons   6 operator (first person + arm)
#   M  walk the operator to the point-and-call mark      F10  end a take (when rehearsing)
#
# The mouse is a normal cursor on the fixed shots (clicks are raycast from the live camera) and captured on 6.
#
# User args (after `--`):
#   --rehearse=NAME   play normally while recording every input, stamped by physics tick -> takes/NAME.json
#   --replay=NAME     feed those inputs back at the same ticks, then quit. The plant is fixed-step, so the take
#                     comes out identical at any frame rate - run it under --write-movie for the real video.
#   --shot=NAME       with --replay: render the take from that camera (wide, sync_side, sync_front, mwe, buttons,
#                     operator). Rehearse once in first person, then replay once per angle. The inputs still aim
#                     from the hidden first-person camera, so everything you did happens exactly as rehearsed.
#   --start=TICK      with --replay: run the sim from tick 0 as the take needs, but only render from TICK on
#                     (the earlier part is simulated with rendering switched off, so it costs almost nothing)
#   --find-start      with --replay (use --headless --fixed-fps 60): print the tick the turbine trip is first reset or
#                     the stop valve first commanded open, then quit
#   --aspect=A        with --replay: override the rehearsal window aspect (takes made before it was recorded)
#   --audio-only      with --replay and --write-movie: never render a frame (tiny, fast); only the recorded audio is wanted.
#                     Positional sounds follow the --shot camera, like the video would.
#   --end=TICK        with --replay: stop after this tick (render a window of the take)
#   --find-ramp       with --replay: print the tick the turbine first turns and the tick it first reaches rated speed, then quit
#   --find-load       with --replay: run the whole take with rendering off and print when the generator is first synchronized,
#                     its MWe then, the peak MWe and the tick it is first within 0.5 MW of that peak
#   --quality=N       with --replay: 1 = project settings, 2 = 4x MSAA at native resolution, 3 = 4x MSAA + 2x supersampling
#   --shots-test=DIR  save a still of every shot to DIR and quit (framing check)

const TAKES_DIR = "res://takes"
const END_KEY = KEY_F10
const TAIL_S = 2.0
const REPLAY_DEVICE = 4242 # replayed events carry this device id; anything else is real hardware
const HOTKEYS = {KEY_1: "wide", KEY_2: "sync_side", KEY_3: "sync_front", KEY_4: "mwe", KEY_5: "buttons", KEY_6: "operator"}
const MARK_EYE = Vector3(0.0, 0.26, -0.62) # operator eye position relative to the synchroscope (world axes)

var mode = "live" # live | rehearse | replay
var take_name = ""
var shots = {}
var current = "operator"
var tick = 0 # physics ticks since the scene came up; every take is stamped in these
var shot_since = 0
var events = []
var end_tick = 0
var next_event = 0
var replay_mouse = Vector2(0.5, 0.5)
var started = false
var built = false
var player
var arm
var dot
var hud
var down_keys = {} # replay: key state fed only by replayed events, never the real keyboard/mouse
var down_phys = {}
var down_buttons = {}
var take_aspect = 0.0 # width/height of the window the take was rehearsed in (0 = unknown, no correction)
var aspect_forced = false
var audio_only = false
var end_override = 0
var find_ramp = false
var find_load = false
var load_sync_tick = -1
var load_sync_mw = 0.0
var load_peak = 0.0
var load_peak_tick = -1
var load_series = []
var load_marks = {}
var ramp_start = -1
var start_tick = 0
var find_start = false
var forced = "" # replay camera, chosen on the command line
var quality = 1
var test_dir = ""
var test_busy = false

func _ready():
	process_priority = 100 # after Player._process so we get the last word on the overlay
	process_physics_priority = -1000 # before everything else, so replayed input lands before the tick it was stamped for
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rehearse="):
			mode = "rehearse"
			take_name = a.get_slice("=", 1)
		elif a.begins_with("--replay="):
			mode = "replay"
			take_name = a.get_slice("=", 1)
		elif a.begins_with("--shot="):
			forced = a.get_slice("=", 1)
		elif a.begins_with("--aspect="):
			take_aspect = float(a.get_slice("=", 1))
			aspect_forced = true
		elif a.begins_with("--end="):
			end_override = int(a.get_slice("=", 1))
		elif a == "--find-load":
			find_load = true
		elif a == "--find-ramp":
			find_ramp = true
		elif a == "--audio-only":
			audio_only = true
		elif a.begins_with("--start="):
			start_tick = int(a.get_slice("=", 1))
		elif a == "--find-start":
			find_start = true
		elif a.begins_with("--quality="):
			quality = int(a.get_slice("=", 1))
		elif a.begins_with("--shots-test="):
			test_dir = a.get_slice("=", 1)

# camera the interaction ray (clicks, hover highlight) is cast from. Replaying a take from a fixed angle must still
# aim from the first-person camera the take was rehearsed with.
func ray_camera() -> Camera3D:
	if mode != "live" and player != null:
		return player.get_node("Camera3D")
	return get_viewport().get_camera_3d()

# input polling for the game. Live: the real devices. Replay: only the take, so touching the keyboard or mouse
# while it renders cannot move the camera.
func key(k) -> bool:
	return down_keys.get(k, false) if mode == "replay" else Input.is_key_pressed(k)

func phys_key(k) -> bool:
	return down_phys.get(k, false) if mode == "replay" else Input.is_physical_key_pressed(k)

func mouse_button(b) -> bool:
	return down_buttons.get(b, false) if mode == "replay" else Input.is_mouse_button_pressed(b)

# clock for anything that flashes or blinks. Wall-clock time runs at the wrong speed against a movie render (frames take
# longer or shorter than the frame time), so a replay uses the game clock: physics ticks.
func game_ms() -> int:
	if mode == "replay":
		return int(tick * 1000.0 / Engine.physics_ticks_per_second)
	return Time.get_ticks_msec()

func mouse_position() -> Vector2:
	var size = get_viewport().get_visible_rect().size
	if mode == "replay":
		return size / 2.0 if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else replay_mouse * size
	return get_viewport().get_mouse_position()

# ------------------------------------------------------------------ shots

func _anchor(name):
	var n = get_tree().current_scene.get_node_or_null("ControlRoom/Templates/" + name)
	return n.global_position if n else Vector3.ZERO

func _shot(name, pos, look, fov, push = 0.0, push_s = 30.0):
	var cam = Camera3D.new()
	cam.fov = fov
	cam.near = 0.02
	add_child(cam)
	shots[name] = {"pos": pos, "look": look, "fov": fov, "push": push, "push_s": push_s, "cam": cam}

func _build():
	built = true
	var S = _anchor("radialgauge") # synchroscope
	var C = _anchor("T_CenterLeft_controller2") # generator load (MWe) controller
	var G = _anchor("T_CenterLeft_edgewisegauge") # MWe gauge
	var B = (_anchor("T_CenterLeft_16mm_pushbutton7") + _anchor("T_CenterLeft_16mm_pushbutton2")) / 2.0
	var M = (C + G) / 2.0
	_shot("wide", Vector3(S.x + 0.30, S.y + 0.22, S.z - 1.15), Vector3(S.x + 0.08, S.y - 0.20, S.z - 0.1), 62.0, 0.10, 40.0)
	_shot("sync_side", S + Vector3(-0.30, 0.17, -0.46), S + Vector3(0.07, 0.0, 0.0), 40.0, 0.05, 30.0)
	_shot("sync_front", S + Vector3(0.0, 0.16, -0.40), S, 36.0, 0.06, 30.0)
	M += Vector3(0.0, -0.03, 0.0)
	_shot("mwe", M + Vector3(0.0, 0.44, -0.56), M, 54.0, 0.04, 30.0)
	# the TURBINE RPM block: demand pair + actual pair, head-on
	var R = (_anchor("T_CenterLeft_edgewisegauge3") + _anchor("T_CenterLeft_edgewisegauge4") + _anchor("T_CenterLeft_edgewisegauge5") + _anchor("T_CenterLeft_edgewisegauge6")) / 4.0
	_shot("rpm", R + Vector3(0.0, 0.17, -0.42) * 0.9, R + Vector3(0.0, -0.01, 0.0), 30.0, 0.0, 30.0)
	var GB = G + Vector3(-0.036, 0.0, 0.0) # centre of the generator gauge block (MEGAWATTS + the two HERTZ), so the synchroscope falls out of frame
	_shot("mw", GB + Vector3(0.0, 0.17, -0.42) * 0.9, GB + Vector3(0.0, -0.01, 0.0), 30.0, 0.0, 30.0)
	_shot("buttons", B + Vector3(0.0, 0.42, -0.50), B, 44.0, 0.05, 30.0)
	arm = get_tree().current_scene.get_node_or_null("CanvasLayer/Control/Arm")
	dot = get_tree().current_scene.get_node_or_null("CanvasLayer/Control/Dot")
	player = get_tree().current_scene.get_node_or_null("Player")

func _update_cam():
	if current == "operator" or not shots.has(current):
		return
	var s = shots[current]
	var f = clamp(float(tick - shot_since) / 60.0 / s.push_s, 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f) # ease the push-in so it never looks like it stops dead
	var p = s.pos.lerp(s.look, f * s.push / maxf(s.pos.distance_to(s.look), 0.01))
	s.cam.look_at_from_position(p, s.look, Vector3.UP)

func select(name):
	if not built or not shots.has(name) and name != "operator":
		return
	current = name
	shot_since = tick
	if name == "operator":
		player.get_node("Camera3D").make_current()
		if mode == "live":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		shots[name].cam.make_current()
		if mode == "live": # rehearsing/replaying keeps the first-person mouse; live play gets a cursor on fixed shots
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_update_cam()

func go_to_mark():
	# stand the operator in front of the synchroscope, looking at it, ready to point and call
	if player == null:
		return
	var eye = _anchor("radialgauge") + MARK_EYE
	player.global_position = eye - Vector3(0, 0.4, 0)
	player.velocity = Vector3.ZERO
	player.rotation = Vector3(0, PI, 0)
	var look = _anchor("radialgauge")
	var cam = player.get_node("Camera3D")
	cam.rotation = Vector3(atan2(look.y - eye.y, absf(look.z - eye.z)) + 0.07, 0, 0) # a touch low so the arm's fingertip lands on the scope
	if mode == "live": # a take keeps whatever angle it is being rendered from
		select("operator")

# ------------------------------------------------------------------ take recording / replay

func _begin():
	if mode == "replay" and not OS.has_feature("movie"):
		AudioServer.set_bus_mute(0, true) # debugging/analysis runs stay silent; a movie render records its audio to the file instead
	Input.use_accumulated_input = mode != "replay" # replay must land input exactly on its tick
	if mode == "replay":
		var f = FileAccess.open("%s/%s.json" % [TAKES_DIR, take_name], FileAccess.READ)
		if f == null:
			push_error("no take %s/%s.json" % [TAKES_DIR, take_name])
			get_tree().quit(1)
			return
		var d = JSON.parse_string(f.get_as_text())
		events = d.events
		end_tick = int(d.end_tick)
		if not aspect_forced:
			take_aspect = float(d.get("aspect", 0.0))
		Settings.hover_descriptions = false # no tooltips in the video
		var vp = get_viewport()
		if quality >= 2:
			vp.msaa_3d = Viewport.MSAA_4X
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0 if quality == 2 else 2.0 # 3: renders at 2x and downsamples = supersampling
		if forced != "":
			select(forced)
		if (start_tick > 0 and not find_start) or find_start or find_ramp or find_load or audio_only:
			RenderingServer.render_loop_enabled = false
		print("[take] replaying %s: %d events, %.1f s" % [take_name, events.size(), end_tick / 60.0])
	elif mode == "rehearse":
		_make_hud()
		print("[take] recording %s - F10 ends the take" % take_name)

func _make_hud():
	var layer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(12, 8)
	hud.add_theme_color_override("font_color", Color(1, 0.35, 0.3))
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)

func _to_dict(e):
	var vs = get_viewport().get_visible_rect().size
	if e is InputEventKey and not e.echo:
		return {"t": "k", "kc": e.keycode, "pk": e.physical_keycode, "p": e.pressed}
	if e is InputEventMouseButton:
		return {"t": "b", "i": e.button_index, "p": e.pressed, "x": e.position.x / vs.x, "y": e.position.y / vs.y, "mk": e.button_mask}
	if e is InputEventMouseMotion:
		return {"t": "m", "x": e.position.x / vs.x, "y": e.position.y / vs.y, "rx": e.relative.x, "ry": e.relative.y, "mk": e.button_mask}
	return null

func _fix_x(x):
	var vs = get_viewport().get_visible_rect().size
	if take_aspect <= 0.0:
		return x
	return 0.5 + (x - 0.5) * take_aspect / (vs.x / vs.y)

func _inject(d):
	var vs = get_viewport().get_visible_rect().size
	var e
	match d.t:
		"k":
			e = InputEventKey.new()
			e.keycode = int(d.kc)
			e.physical_keycode = int(d.pk)
			e.pressed = d.p
			down_keys[e.keycode] = e.pressed
			down_phys[e.physical_keycode] = e.pressed
		"b":
			e = InputEventMouseButton.new()
			e.button_index = int(d.i)
			e.pressed = d.p
			e.button_mask = int(d.mk)
			e.position = Vector2(_fix_x(d.x), d.y) * vs
			e.global_position = e.position
			replay_mouse = Vector2(_fix_x(d.x), d.y)
			down_buttons[e.button_index] = e.pressed
		"m":
			e = InputEventMouseMotion.new()
			e.position = Vector2(_fix_x(d.x), d.y) * vs
			e.global_position = e.position
			# Godot scales injected motion by (viewport / window) through the stretch transform; the take already holds the
			# scaled values, so pre-divide or look speed comes out wrong whenever the window is not the render size
			var k = minf(float(get_window().size.x) / vs.x, float(get_window().size.y) / vs.y)
			e.relative = Vector2(d.rx, d.ry) * k
			e.screen_relative = e.relative
			e.button_mask = int(d.mk)
			replay_mouse = Vector2(_fix_x(d.x), d.y)
	if e:
		e.device = REPLAY_DEVICE
		Input.parse_input_event(e)

func _save_take():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TAKES_DIR))
	var f = FileAccess.open("%s/%s.json" % [TAKES_DIR, take_name], FileAccess.WRITE)
	var vs = get_viewport().get_visible_rect().size
	f.store_string(JSON.stringify({"ticks_per_second": Engine.physics_ticks_per_second, "aspect": vs.x / vs.y, "end_tick": tick, "events": events}))
	f.close()
	print("[take] saved %s/%s.json: %d events, %.1f s" % [TAKES_DIR, take_name, events.size(), tick / 60.0])

func _input(event):
	if mode == "replay" and event.device != REPLAY_DEVICE:
		get_viewport().set_input_as_handled() # we are first in line (see _physics_process): real input never reaches the game
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == END_KEY:
			if mode == "rehearse":
				_save_take()
				get_tree().quit()
			return
		if mode == "rehearse":
			events.append([tick, _to_dict(event)])
		_hotkey(event.keycode)
		return
	if mode == "rehearse":
		var d = _to_dict(event)
		if d != null:
			events.append([tick, d])

func _hotkey(code):
	if HOTKEYS.has(code) and mode == "live": # takes are rehearsed in first person; angles are picked at replay
		select(HOTKEYS[code])
	elif HOTKEYS.has(code):
		pass
		select(HOTKEYS[code])
	elif code == KEY_M:
		go_to_mark()

func _physics_process(_dt):
	if not started:
		var sc = get_tree().current_scene
		if sc == null or not sc.is_node_ready() or sc.get_node_or_null("Player") == null:
			return
		started = true
		if mode == "replay":
			get_parent().move_child(self, get_parent().get_child_count() - 1) # _input runs last-child-first, so this puts us ahead of the scene
		_build()
		_begin()
		if test_dir != "":
			_run_shots_test()
	if mode == "replay":
		if find_start:
			var t = Plant.MainTurbine
			if not t.tripped or Plant.TurbineStopValve.commandOpen:
				print("[take] START_TICK %d (%s)" % [tick, "trip reset" if not t.tripped else "stop valve open"])
				get_tree().quit()
				return
		if find_load:
			var tl = Plant.MainTurbine
			if tl.getSynced():
				if load_sync_tick < 0:
					load_sync_tick = tick
					load_sync_mw = tl.getMw()
				load_series.append([tick, tl.getMw()])
				for th in [0.5, 150.0, 155.0]:
					if tl.getMw() >= th and not load_marks.has(th):
						load_marks[th] = tick
						print("[take] MW_REACHED %.1f at tick %d" % [th, tick])
				if tl.getMw() > load_peak:
					load_peak = tl.getMw()
		if find_ramp:
			var tt = Plant.MainTurbine
			if ramp_start < 0 and tt.rpm > 1.0:
				ramp_start = tick
				print("[take] RAMP_START %d" % tick)
			if ramp_start >= 0 and tt.rpm >= 0.999 * tt.RATED_RPM:
				print("[take] RAMP_END %d" % tick)
				get_tree().quit()
				return
		if end_override > 0 and tick > end_override:
			print("[take] done at tick %d (window end)" % tick)
			get_tree().quit()
			return
		if start_tick > 0 and tick == start_tick:
			if not audio_only:
				RenderingServer.render_loop_enabled = true
			print("[take] START_FRAME %d" % Engine.get_process_frames())
		while next_event < events.size() and int(events[next_event][0]) <= tick:
			_inject(events[next_event][1])
			next_event += 1
		if tick > end_tick + int(TAIL_S * 60.0):
			if find_load:
				var first_near = -1
				for pt in load_series:
					if pt[1] >= load_peak - 0.5:
						first_near = pt[0]
						break
				print("[take] LOAD sync_tick %d mw_at_sync %.2f peak_mw %.2f near_peak_tick %d" % [load_sync_tick, load_sync_mw, load_peak, first_near])
			var t = Plant.MainTurbine
			print("[take] done at tick %d: rpm %.1f  target %.0f  synced %s  %.1f MW  load setpoint %.4f" % [tick, t.getRpm(), t.getRpmTarget(), str(t.getSynced()), t.getMw(), Plant.TurbineController.getDemand()])
			get_tree().quit()
			return
		if tick % 300 == 0:
			print("[take] %.0f%%" % (100.0 * tick / maxf(end_tick + TAIL_S * 60.0, 1.0)))
	_update_cam()
	tick += 1

func _process(_dt):
	if not built:
		return
	if current != "operator" or mode == "replay":
		if dot:
			dot.visible = false
	if arm:
		if current != "operator":
			arm.visible = false
		elif test_busy:
			arm.visible = true # framing check shows the arm too
	if hud:
		var s = int(tick / 60.0)
		hud.text = "REC  %02d:%02d   (first person - angles are chosen at replay)\nM = operator mark   F10 = end take" % [s / 60, s % 60]

# ------------------------------------------------------------------ framing check

func _run_shots_test():
	test_busy = true
	DirAccess.make_dir_recursive_absolute(test_dir)
	var probes = {"synchroscope": "radialgauge", "rpm gauge": "T_CenterLeft_edgewisegauge3", "MW gauge": "T_CenterLeft_edgewisegauge", "MW controller": "T_CenterLeft_controller2", "RPM-500 button": "T_CenterLeft_16mm_pushbutton2", "RAISE": "T_CenterLeft_controller2/RAISE"}
	for name in ["wide", "sync_side", "sync_front", "mwe", "buttons", "rpm", "mw", "operator_mark"]:
		if name == "operator_mark":
			go_to_mark()
		else:
			select(name)
		for i in 8:
			await get_tree().process_frame
		var img = get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [test_dir, name])
		if name != "operator_mark":
			var cam = shots[name].cam
			var vs = get_viewport().get_visible_rect().size
			for k in probes:
				var n = get_tree().current_scene.get_node("ControlRoom/Templates/" + probes[k])
				var p = cam.unproject_position(n.global_position) / vs
				print("[shot] %-10s %-15s %.3f %.3f" % [name, k, p.x, p.y])
	get_tree().quit()
