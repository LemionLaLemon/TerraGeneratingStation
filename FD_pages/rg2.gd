extends Control

const PA_TO_TORR = 0.0075006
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
	$RUN/Label.text = "STO" if rga.hold else "RUN"
	$RUN.color = Color(0, 1, 0) if rga.hold else (Color(1, 0, 0) if clk else Color(0, 0, 0))
	for i in range(1, BARS + 1):
		var mass = i + rga.Offset
		var pressure = rga.spectrum[mass] if mass < rga.spectrum.size() else 0.0
		var bar = $Graph.get_node(str(i))
		bar.pivot_offset = Vector2(bar.size.x * 0.5, bar.size.y)
		bar.set_value(pressure * PA_TO_TORR)
