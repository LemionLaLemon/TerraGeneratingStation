extends Control

const PUMP_CLOSED = preload("res://imported/PUMP_CLOSED.png")
const PUMP_TRIPPED = preload("res://imported/PUMP_TRIPPED.png")

func refresh():
	$P704RPM.text = Common.sig((Plant.CondensatePumpA.getRpm()), 4)
	$P705RPM.text = Common.sig((Plant.CondensatePumpB.getRpm()), 4)
	$P706RPM.text = Common.sig((Plant.FeedwaterPumpA.getRpm()), 4)
	$P707RPM.text = Common.sig((Plant.FeedwaterPumpB.getRpm()), 4)
	
	$COND100LEVEL.text = Common.sig((Plant.MainCondenser.fill_fraction() * 2), 4)
	
	$P704.texture = PUMP_CLOSED if Plant.CondensatePumpA.energized() else PUMP_TRIPPED
	$P705.texture = PUMP_CLOSED if Plant.CondensatePumpB.energized() else PUMP_TRIPPED
	$P706.texture = PUMP_CLOSED if Plant.FeedwaterPumpA.energized() else PUMP_TRIPPED
	$P707.texture = PUMP_CLOSED if Plant.FeedwaterPumpB.energized() else PUMP_TRIPPED

	$COND100BAR.set_value(Plant.MainCondenser.fill_fraction())
