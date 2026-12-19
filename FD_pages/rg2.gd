extends Control

const UNIT_SCALE = 1.0 # the page axis (1e-9 .. 1e-1) is in Pa, same as the plant. 0.0075006 would show Torr
const BARS = 60
var clk: bool = false
var clkct: int = 0

func refresh():
	clkct += 1
	if clkct >= 2:
		clk = not clk
		clkct = 0
	var rga = Plant.RGA
	if rga == null:
		return
	$RUN/Label.text = "HLD" if rga.hold else "RUN"
	$RUN.color = Color(1, 1, 0) if rga.hold else (Color(1, 0, 0) if clk else Color(0, 0, 0))
	for i in range(1, BARS + 1):
		var mass = i + rga.Offset
		var pressure = rga.spectrum[mass] if mass < rga.spectrum.size() else 0.0
		var bar = $Graph.get_node(str(i))
		bar.pivot_offset = Vector2(bar.size.x * 0.5, bar.size.y)
		bar.set_value(pressure * UNIT_SCALE)
	_cursor(rga)
	for label in $XLabels.get_children():
		label.text = str((int(label.name) * 6) + rga.Offset)

func _cursor(rga):
	var on = Plant.RGAMassCursorEnableBreaker.energized()
	var arrow = $Cursor_Template
	var i = rga.Cursor - rga.Offset
	arrow.visible = on and i >= 1 and i <= BARS
	if on and i >= 1 and i <= BARS:
		var bar = $Graph.get_node(str(i))
		var top = bar.size.y * (1.0 - bar.scale.y) # bars scale up from their bottom edge
		arrow.size = Vector2(9, 10)
		arrow.position = $Graph.position + bar.position + Vector2(bar.size.x * 0.5 - arrow.size.x * 0.5, top - arrow.size.y)
	var mass = rga.Cursor
	$CURSORPOS.text = str(mass) if on else ""
	$PRESSURE.text = _sci(rga.spectrum[mass] * UNIT_SCALE) if on and mass < rga.spectrum.size() else ""

# 1.00e-9 style
func _sci(v: float) -> String:
	if v <= 0.0:
		return "0.00e0"
	var e = int(floor(log(v) / log(10.0)))
	var m = v / pow(10.0, e)
	if m >= 9.995:
		m = 1.0
		e += 1
	return "%.2f" % m + "e" + str(e)
