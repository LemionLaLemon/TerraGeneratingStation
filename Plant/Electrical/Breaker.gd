class_name Breaker
extends ElectricalLink

func _init(from, to, Closed = false):
	super(from, to)
	closed = Closed
	
func close():
	print(self)
	print_stack()
	closed = true

func open():
	closed = false
	
func isClosed():
	return closed

func isOpen():
	return not closed
