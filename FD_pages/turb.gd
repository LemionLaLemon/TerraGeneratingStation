extends Control

const VALVE_CLOSED = preload("res://imported/VALVE_CLOSED.png")
const VALVE_OPEN = preload("res://imported/VALVE_OPEN.png")

func refresh():
	$CONTROLVALVEPOS.text = "%d" % (Plant.TurbineControlValve.getPosition() * 100)
	$BPVAPOS.text = "%d" % (Plant.BPVA.getPosition() * 100)
	$BPVBPOS.text = "%d" % (Plant.BPVB.getPosition() * 100)
	$BPVCPOS.text = "%d" % (Plant.BPVC.getPosition() * 100)
	$BPVDPOS.text = "%d" % (Plant.BPVD.getPosition() * 100)
	
	$MTRPM.text = "%d" % Plant.MainTurbine.getRpm()
	$DEHRPM.text = "%d" % Plant.MainTurbine.getRpmTarget()
	var avgPsigSetpoint = (Plant.BPVAController.getDemand() + Plant.BPVBController.getDemand() + Plant.BPVCController.getDemand() + Plant.BPVDController.getDemand()) / 4
	$DEHPSIG.text = "%d" % (avgPsigSetpoint * 1000)
	$DEHMW.text = "%d" % Plant.TurbineController.getDemand()
	
	$GENHZ.text = "%.1f" % (Plant.MainTurbine.getRpm() / 30.0)
	$GENDEG.text = "%.2f" % (Plant.MainTurbine.getPhase() if not Plant.MainTurbine.getSynced() else 0.0)
	$GENMW.text = "%d" % Plant.MainTurbine.getMw()
	
	$STOPVALVE.texture = VALVE_OPEN if Plant.TurbineStopValve.isOpen() else VALVE_CLOSED
	$CONTROLVALVE.texture = VALVE_OPEN if Plant.TurbineControlValve.isOpen() else VALVE_CLOSED
	$BPVA.texture = VALVE_OPEN if Plant.BPVA.isOpen() else VALVE_CLOSED
	$BPVB.texture = VALVE_OPEN if Plant.BPVB.isOpen() else VALVE_CLOSED
	$BPVC.texture = VALVE_OPEN if Plant.BPVC.isOpen() else VALVE_CLOSED
	$BPVD.texture = VALVE_OPEN if Plant.BPVD.isOpen() else VALVE_CLOSED
