extends Control

const PUMP_CLOSED = preload("res://imported/PUMP_CLOSED.png")
const PUMP_TRIPPED = preload("res://imported/PUMP_TRIPPED.png")

func refresh():
	$P706RPM.text = Common.sig((Plant.FeedwaterPumpA.getRpm()), 4)
	$P707RPM.text = Common.sig((Plant.FeedwaterPumpB.getRpm()), 4)
	
	$P706.texture = PUMP_CLOSED if Plant.FeedwaterPumpA.energized() else PUMP_TRIPPED
	$P707.texture = PUMP_CLOSED if Plant.FeedwaterPumpB.energized() else PUMP_TRIPPED
