extends Control

const LO = 1e-9
const HI = 1e-0
const MASSES = [-1, 4, 32, 40] # per channel, -1 = all masses (total)

var window_s: float = 600.0
var _hist: Array = [] # [time_s, [v_ch1 .. v_ch4]] in Pa, oldest first
var _lastSample: float = -1e9

var clk: bool = false
var clkct: int = 0

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _total(rga) -> float:
	var sum = 0.0
	for m in range(1, rga.spectrum.size()):
		sum += rga.spectrum[m]
	return sum

func refresh():
	clkct += 1
	if clkct >= 2:
		clk = not clk
		clkct = 0
	var rga = Plant.RGA
	if rga == null:
		return
	$RUN/Label.text = "HLD" if rga.trendHold else "RUN" # Trend View RUN / HOLD
	$RUN.color = Color(1, 1, 0) if rga.trendHold else (Color(1, 0, 0) if clk else Color(0, 0, 0))
	$REC.color = Color(0, 1, 0) if rga.trendHold else Color(1, 0, 0)

	var now = _now()
	var vals = []
	for ch in MASSES.size():
		var m = MASSES[ch]
		var pa = _total(rga) if m < 0 else (rga.spectrum[m] if m < rga.spectrum.size() else 0.0)
		vals.append(pa) # Pa, same as the plant and the page axis
	# one sample per pixel of the window is plenty; the trailing point below keeps the trace reaching the edge
	var w = $CH1.size.x
	if now - _lastSample >= window_s / w:
		_lastSample = now
		_hist.append([now, vals])
	while _hist.size() > 0 and now - _hist[0][0] > window_s * 1.02:
		_hist.pop_front()
	if rga.trendHold:
		return # frozen on screen; samples above keep being recorded
	for ch in MASSES.size():
		_plot(ch, now, vals[ch])

func _plot(ch: int, now: float, current: float):
	var host: Control = get_node("CH%d" % (ch + 1))
	var line: Line2D = host.get_node("Line2D")
	var w = host.size.x
	var h = host.size.y
	var pts = PackedVector2Array()
	for s in _hist:
		var x = w - (now - s[0]) / window_s * w
		if x < -2.0:
			continue
		pts.append(Vector2(x, _y(s[1][ch], h)))
	pts.append(Vector2(w, _y(current, h))) # live edge
	line.points = pts

func _y(v: float, h: float) -> float:
	var frac = inverse_lerp(log(LO), log(HI), log(maxf(v, LO * 0.001)))
	return h * (1.0 - clampf(frac, 0.0, 1.0))
