extends Control

const PUMP_CLOSED = preload("res://imported/PUMP_CLOSED.png")
const PUMP_TRIPPED = preload("res://imported/PUMP_TRIPPED.png")
const VALVE_CLOSED = preload("res://imported/VALVE_CLOSED.png")
const VALVE_OPEN = preload("res://imported/VALVE_OPEN.png")

func _valve(node: TextureRect, valve):
	node.texture = VALVE_OPEN if valve.isOpen() else VALVE_CLOSED

func refresh():
	$P704RPM.text = Common.sig((Plant.CondensatePumpA.getRpm()), 4)
	$P705RPM.text = Common.sig((Plant.CondensatePumpB.getRpm()), 4)
	$P706RPM.text = Common.sig((Plant.FeedwaterPumpA.getRpm()), 4)
	$P707RPM.text = Common.sig((Plant.FeedwaterPumpB.getRpm()), 4)
	$P708RPM.text = Common.sig((Plant.AuxFeedwaterPumpA.getRpm()), 4)
	$P709RPM.text = Common.sig((Plant.AuxFeedwaterPumpB.getRpm()), 4)

	$P704.texture = PUMP_CLOSED if Plant.CondensatePumpA.energized() else PUMP_TRIPPED
	$P705.texture = PUMP_CLOSED if Plant.CondensatePumpB.energized() else PUMP_TRIPPED
	$P706.texture = PUMP_CLOSED if Plant.FeedwaterPumpA.energized() else PUMP_TRIPPED
	$P707.texture = PUMP_CLOSED if Plant.FeedwaterPumpB.energized() else PUMP_TRIPPED
	$P708.texture = PUMP_CLOSED if Plant.AuxFeedwaterPumpA.energized() else PUMP_TRIPPED
	$P709.texture = PUMP_CLOSED if Plant.AuxFeedwaterPumpB.energized() else PUMP_TRIPPED

	$CSTLEVEL.text = Common.sig(Plant.CST.getLevel(), 4)
	$COND100LEVEL.text = Common.sig(Plant.MainCondenser.getLevel(), 4)
	$HX700LEVEL.text = Common.sig(Plant.LowPressureFeedwater.getLevel(), 4)
	$HX700TEMP.text = Common.sig(Units.KtoC(Plant.LowPressureFeedwater.getTemperature()), 4)
	$HX701LEVEL.text = Common.sig(Plant.HighPressureFeedwater.getLevel(), 4)
	$HX701TEMP.text = Common.sig(Units.KtoC(Plant.HighPressureFeedwater.getTemperature()), 4)
	$SG700LEVEL.text = Common.sig(Plant.SGSecondary.getLevel(), 4)
	$SG700TEMP.text = Common.sig(Units.KtoC(Plant.SGSecondary.getTemperature()), 4)
	$SG700PRESSURE.text = Common.sig(Plant.SGSecondary.getPressure() / 1.0e6, 4)

	$TK700BAR.set_value(Plant.CST.getLevel())
	$COND100BAR.set_value(Plant.MainCondenser.getLevel())
	$SG700BAR.set_value(Plant.SGSecondary.getLevel())

	# valve percent open is the valve's travel (0 to 100)
	$V702POS.text = Common.sig(Plant.V702.getPosition() * 100.0, 4)
	$V703POS.text = Common.sig(Plant.V703.getPosition() * 100.0, 4)
	$V704POS.text = Common.sig(Plant.V704.getPosition() * 100.0, 4)
	$V705POS.text = Common.sig(Plant.V705.getPosition() * 100.0, 4)
	_valve($V700, Plant.V700)
	_valve($V701, Plant.V701)
	_valve($V702, Plant.V702)
	_valve($V703, Plant.V703)
	_valve($V704, Plant.V704)
	_valve($V705, Plant.V705)
