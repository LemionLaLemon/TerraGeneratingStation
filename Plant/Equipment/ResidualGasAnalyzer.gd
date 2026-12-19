class_name ResidualGasAnalyzer
extends RefCounted

# assume differential pumping 100mPa -> 10mPa even tho we have no pumps
const INTERLOCK_PRESSURE = 0.1 # Pa, 100mPa
const SAMPLE_RATIO = 0.1
const MINIMUM_PRSESURE = 1e-9 # Pa
const RESPONSE_TIME = 0.25

var source: IdealContainer
var interlock: bool
var gates = []
var spectrum = PackedFloat32Array()
var filament: Breaker # filament power
var Offset: int = 0 # min 1 max 100 graph offset
var hold: bool = false # Mass Sweep HOLD: the trace stops updating

const CRACK = { 18: {17: 0.21, 16: 0.01}, 28: {14: 0.07}, 32: {16: 0.11}, 44: {28: 0.11} } # Random peaks

func _init(Source, Supply):
	source = Source
	filament = Supply
	spectrum.resize(101) # 100 elements (0 indexed garbage whatnot why do we not have an element 0??)
	spectrum.fill(MINIMUM_PRSESURE)

func _gateFactor():
	var f = 1.0
	for gate in gates:
		if gate.has_method("getPosition"):
			f *= gate.getPosition()
		elif not gate.isOpen():
			return 0.0
	return f

func step(dt):
	interlock = source.getPressure() > INTERLOCK_PRESSURE
	if interlock:
		for gate in gates:
			if gate.has_method("open"):
				gate.open()
	if hold:
		return
	var target = PackedFloat32Array()
	target.resize(spectrum.size())
	target.fill(MINIMUM_PRSESURE)
	if not interlock and filament and filament.isClosed():
		var flow = _gateFactor() * SAMPLE_RATIO
		for content in source.contents:
			if not Common.MolarMass.has(content):
				continue
			var mol = source.contents[content] / Common.MolarMass[content]
			var partial = mol * Common.R * source.temperature / source.volume * flow
			var mass = clampi(int(round(Common.MolarMass[content] * 1000.0)), 1, 50)
			target[mass] += partial
			if CRACK.has(mass):
				for fragment in CRACK[mass]:
					target[fragment] += partial * CRACK[mass][fragment]
	for mass in range(1, spectrum.size()):
		spectrum[mass] = target[mass] * randf_range(1.0, 1.5)
