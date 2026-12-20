class_name ReactorProtectionSystem
extends RefCounted

# Basically just two relays for RPS (normally open)
# and then a crap ton of other relays for each trip condition

var relays: Dictionary
var rpsTripLatch: bool = false

func _init(K14A, K14B, K13A, K13B, K1, K2, K3, K4, K5, K6, K7):
	relays["manualA"] = K13A
	relays["manualB"] = K13B
	relays["RPSA"] = K14A
	relays["RPSB"] = K14B
	relays["plasmaDisruption"] = K1
	relays["safetyMargin"] = K2
	relays["plasmaDensity"] = K3
	relays["plasmaShift"] = K4
	relays["PRTempHi"] = K5
	relays["DVTempHi"] = K6
	relays["SGTempHi"] = K7

var excludedRelays = ["manualA", "manualB", "RPSA", "RPSB"]

func isClosed() -> bool:
	# Channel A
	var ATripped = relays["manualA"].isOpen() or relays["RPSA"].isOpen()
	if ATripped:
		return ATripped
	for relay in relays:
		if relay not in excludedRelays:
			if relay.isOpen():
				ATripped = true
	return ATripped
	# Channel B
	var BTripped = relays["manualB"].isOpen() or relays["RPSB"].isOpen()
	if BTripped:
		return BTripped
	for relay in relays:
		if relay not in excludedRelays:
			if relay.isOpen():
				BTripped = true
	return BTripped

func step(_dt):
	if relays["RPSA"].isOpen() and relays["RPSB"].isOpen() and not rpsTripLatch:
		rpsTripLatch = true
		if not Plant.ArgonInjectionFailure.isClosed(): # failure: the argon injection does not fire
			Plant.TerraTokamak.add(Common.Materials.Ar, 0.004)
	
	if relays["manualA"].isOpen():
		relays["RPSA"].open()
	
	if relays["manualB"].isOpen():
		relays["RPSB"].open()
	
	# RPS Bypass
	if Plant.RPSBypass.isClosed():
		return
	
	# Trip conditions
	# Put all conditions on bus A for convenience
	if Plant.TerraTokamak.disrupting > 0.0:
		relays["plasmaDisruption"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if Plant.TerraTokamak.plasmaCurrent > 0.0 and Plant.TerraTokamak.plasmaQ95 < 2.5:
		relays["safetyMargin"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if Plant.TerraTokamak.plasmaCurrent > 0.0 and Plant.TerraTokamak.ne < 3.0e17:
		relays["plasmaDensity"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if (Plant.TerraTokamak.plasmaShift > 1.5 * Plant.TerraTokamak.gapIn) or Plant.TerraTokamak.plasmaShift < -0.8 * Plant.TerraTokamak.gapIn:
		relays["plasmaShift"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if (Plant.PrimaryHeatLoop.getTemperature() > 613.15):
		relays["PRTempHi"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if (Plant.PreheatingHeatLoop.getTemperature() > 613.15):
		relays["DVTempHi"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()
	
	if (Plant.SGSecondary.getTemperature() > 563.15):
		relays["SGTempHi"].open()
		relays["RPSA"].open()
		relays["RPSB"].open()
		relays["manualA"].open()
		relays["manualB"].open()

func resetRPSA():
	relays["manualA"].close()
	if relays["manualA"].isClosed() and relays["manualB"].isClosed():
		for relay in relays:
			if relay not in excludedRelays:
				relays[relay].close()
		relays["RPSA"].close()
		relays["RPSB"].close()
		rpsTripLatch = false

func resetRPSB():
	relays["manualB"].close()
	if relays["manualA"].isClosed() and relays["manualB"].isClosed():
		for relay in relays:
			if relay not in excludedRelays:
				relays[relay].close()
		relays["RPSA"].close()
		relays["RPSB"].close()
		rpsTripLatch = false
