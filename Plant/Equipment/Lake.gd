class_name Lake
extends GenericContainer

func _init():
	super(0.0, Units.CtoK(22.0), 1.0e9, {Common.Materials.Water: 1.0e12})

func add(_stuff, amount, _temp = temperature):
	return amount

func take(_stuff, amount):
	return amount

func addHeat(_q):
	pass
