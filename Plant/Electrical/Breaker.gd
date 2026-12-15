class_name Breaker
extends ElectricalLink
var pressDir: int = 0 # Tweening replication to clients

func _init(from, to, Closed = false):
	super(from, to)
	closed = Closed
	
func close():
	closed = true

func open():
	closed = false
	
func isClosed():
	return closed

func isOpen():
	return not closed
