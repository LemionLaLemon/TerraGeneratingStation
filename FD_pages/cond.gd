extends Control

const PUMP_CLOSED = preload("res://imported/PUMP_CLOSED.png")
const PUMP_TRIPPED = preload("res://imported/PUMP_TRIPPED.png")

func refresh():
	$P802RPM.text = Common.sig((Plant.CondCircPumpA.getRpm()), 4)
	$P803RPM.text = Common.sig((Plant.CondCircPumpB.getRpm()), 4)
	$P704RPM.text = Common.sig((Plant.CondensatePumpA.getRpm()), 4)
	$P705RPM.text = Common.sig((Plant.CondensatePumpB.getRpm()), 4)
	
	$CONDLEVEL.text = Common.sig((Plant.MainCondenser.fill_fraction() * 2), 4)

	$P704.texture = PUMP_CLOSED if Plant.CondensatePumpA.energized() else PUMP_TRIPPED
	$P705.texture = PUMP_CLOSED if Plant.CondensatePumpB.energized() else PUMP_TRIPPED
	$P802.texture = PUMP_CLOSED if Plant.CondCircPumpA.energized() else PUMP_TRIPPED
	$P803.texture = PUMP_CLOSED if Plant.CondCircPumpB.energized() else PUMP_TRIPPED
