class_name Atmosphere
extends IdealContainer

const AIR_MASS = 1.0e12 # kg, effectively inexhaustible; take() never depletes it

func _init(Temperature):
	super(-INF, Temperature, 101325, 0, {Common.Materials.Air: AIR_MASS})

func getPressure():
	return 101325.0 # PaA

func getTemperature():
	return temperature

func total_volume():
	return INF

func fill_fraction():
	return 0.0

func total_mass():
	return AIR_MASS

func add(_stuff, amount, _temp = temperature):
	return amount

func take(_stuff, amount):
	return amount
