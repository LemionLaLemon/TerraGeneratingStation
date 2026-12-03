class_name SteamHeader
extends IdealContainer

var pressureMPa: float = 0.0

func step(dt):
	pressureMPa = getPressure() / 1.0e6
