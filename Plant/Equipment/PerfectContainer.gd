class_name PerfectContainer
extends GenericContainer

var holdPressure: float = 15.5e6

func _init(Elevation, Temperature, HoldPressure, Volume = 1.0, Contents = {}):
	super(Elevation, Temperature, Volume, Contents)
	holdPressure = HoldPressure
	ratedPressure = HoldPressure

func getPressure():
	return holdPressure
