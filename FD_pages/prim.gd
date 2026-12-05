extends Control

const PUMP_CLOSED = preload("res://imported/PUMP_CLOSED.png")
const PUMP_TRIPPED = preload("res://imported/PUMP_TRIPPED.png")

func refresh():
	$P700RPM.text = Common.sig((Plant.ReactorCoolantPumpA.getRpm()), 4)
	$P701RPM.text = Common.sig((Plant.ReactorCoolantPumpB.getRpm()), 4)
	$P702RPM.text = Common.sig((Plant.DivertorPreheatPumpA.getRpm()), 4)
	$P703RPM.text = Common.sig((Plant.DivertorPreheatPumpB.getRpm()), 4)
	
	$PRIMTEMP.text = Common.sig((Units.KtoC(Plant.PrimaryHeatLoop.getTemperature())), 4)
	$SECTEMP.text = Common.sig((Units.KtoC(Plant.PreheatingHeatLoop.getTemperature())), 4)
	
	$P700.texture = PUMP_CLOSED if Plant.ReactorCoolantPumpA.energized() else PUMP_TRIPPED
	$P701.texture = PUMP_CLOSED if Plant.ReactorCoolantPumpB.energized() else PUMP_TRIPPED
	$P702.texture = PUMP_CLOSED if Plant.DivertorPreheatPumpA.energized() else PUMP_TRIPPED
	$P703.texture = PUMP_CLOSED if Plant.DivertorPreheatPumpB.energized() else PUMP_TRIPPED
