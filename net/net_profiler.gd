extends Node
# Opt-in diagnostics: run the game with TERRA_PROFILE=/path/to/log.txt (and optionally TERRA_AUTOJOIN=CODE).
# Writes one summary line per second and one line for every frame over HITCH_MS, with what the network had just delivered,
# so a lag report can be told apart as "frame took long" (this machine) or "nothing arrived" (the path to the server).

const HITCH_MS := 40.0

var _f: FileAccess
var _t0 := 0
var _last_frame := 0
var _frames := 0
var _worst := 0.0
var _hitches := 0
var _state_n := 0
var _state_bytes := 0
var _state_last := 0
var _state_gap := 0
var _pose_last := 0
var _pose_gap := 0
var _next_sum := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_f = FileAccess.open(OS.get_environment("TERRA_PROFILE"), FileAccess.WRITE)
	_t0 = Time.get_ticks_msec()
	_next_sum = _t0 + 1000
	_log("start %s %s fps_cap=%d vsync=%d" % [RenderingServer.get_video_adapter_name(), OS.get_name(), Engine.max_fps, DisplayServer.window_get_vsync_mode()])

func _log(s: String) -> void:
	_f.store_line("%7.2f %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, s])
	_f.flush()

func state(d: Array) -> void:
	var n := Time.get_ticks_msec()
	if _state_last > 0:
		_state_gap = maxi(_state_gap, n - _state_last)
	_state_last = n
	_state_n += 1
	_state_bytes += var_to_bytes(d).size()

func pose() -> void:
	var n := Time.get_ticks_msec()
	if _pose_last > 0:
		_pose_gap = maxi(_pose_gap, n - _pose_last)
	_pose_last = n

func _process(_dt: float) -> void:
	var n := Time.get_ticks_msec()
	if _last_frame > 0:
		var ms := float(n - _last_frame)
		_frames += 1
		_worst = maxf(_worst, ms)
		if ms > HITCH_MS:
			_hitches += 1
			_log("HITCH %.0f ms  process=%.1f physics=%.1f  last state msg %d ms ago, last pose %d ms ago  draws=%d objs=%d nodes=%d" % [
				ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				n - _state_last, n - _pose_last, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	_last_frame = n
	if n >= _next_sum:
		_next_sum = n + 1000
		_log("sec fps=%d worst=%.0fms hitches=%d | state msgs=%d bytes=%d maxgap=%dms | pose maxgap=%dms" % [_frames, _worst, _hitches, _state_n, _state_bytes, _state_gap, _pose_gap])
		_frames = 0; _worst = 0.0; _hitches = 0; _state_n = 0; _state_bytes = 0; _state_gap = 0; _pose_gap = 0
