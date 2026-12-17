class_name Tokamak
extends IdealContainer

# Measured from blender
var MeasuredVolume = 18052.1095 # m^3
var OuterDiameter = 44.1104
var OuterWidth = 14.9689
var InnerWidth = 13.8225
var InnerHeight = 21.5684

# Derived
var MajorRadius = OuterDiameter / 2 - OuterWidth / 2
var MinorRadius = InnerWidth / 2
var AspectRatio = MajorRadius / MinorRadius
var Elongation = InnerHeight / InnerWidth

# Visual
var MaterialOverride

# Magnets
var TF
var EF
var CS
var VS

# Neutral Beams
var beams = []

# Constants
const MU0 = 4.0e-7 * PI
const CS_PLASMA_M = 0.05
const AVOGADRO = 6.02214076e23
const BREAKDOWN_VLOOP = 1.0
const BREAKDOWN_BT = 1.0
const BREAKDOWN_PURITY = 0.9
const BREAKDOWN_PRESSURE = 0.05
const EV = 1.602176634e-19 
const TAU_E = 1.0
const TAU_P = 30.0
const TAU_FUEL = 5.0
const EF_FIELD_SCALE = 0.07
const Q_MIN = 2.0
const NE_MIN = 1.0e17
const DISRUPT_TIME = 0.6
const IP_FLATTOP = 14.0e6
const NE_REF = 3.0e19
const TE_REF = 1000.0
const NBCD_GAMMA = 0.2
const P_LH = 12.0e6
const ROT_MAX = 49.0
const ROT_REF_P = 20.0e6
const TAU_ROT = 2.0
const ELM_PERIOD = 1.5
const ELM_LEN = 0.15
const E_FUSION = 17.6e6 * EV
const ALPHA_FRAC = 0.2
const PROFILE_PEAK = 1.5
# Non-fuel gases, lumped into the plasma the same way as D2.
# [radiating atoms per molecule, electrons per radiating atom (fully stripped, incl. any H),
#  coronal Lz peak W m^3, peak Te eV, log-width, Z]  (approximate)
const IMPURITY = {
	Common.Materials.N2: [2.0, 7.0, 1.0e-31, 15.0, 1.0, 7.0],
	Common.Materials.O2: [2.0, 8.0, 1.0e-31, 25.0, 1.0, 8.0],
	Common.Materials.O: [1.0, 8.0, 1.0e-31, 25.0, 1.0, 8.0],
	Common.Materials.H2O: [1.0, 10.0, 1.0e-31, 25.0, 1.0, 8.0],
	Common.Materials.Ar: [1.0, 18.0, 2.0e-31, 20.0, 2.0, 18.0],
}
const ROT_INTRINSIC = 0.3 # rad/s per (MJ / MA), Rice-style intrinsic rotation

# Primary Heat
const BLANKET_M = 1.2

# Plasma Variables
var plasmaCurrent: float = 0.0
var plasmaTemp: float = 0.0
var plasmaMajor: float
var plasmaMinor: float
var plasmaShift: float = 0.0
var plasmaElong: float
var lastCS: float = 0.0
var bvFlatTop: float
var gapOut: float
var gapIn: float
var plasmaQ95: float = 15.0
var pNBI: float = 0.0
var pFus: float = 0.0
var pAlpha: float = 0.0
var pBlanket: float = 0.0
var pExhaust: float = 0.0
var plasmaH: float = 0.0
var plasmaRot: float = 0.0
var elmClock: float = 0.0
var elmPulse: float = 0.0
var plasmaAngle: float = 0.0
var pressure: float = 0.0
var pressureMPa: float = 0.0
var plasmaTime: float = 0.0
var lastPulse: float = 0.0
var lastReal: float = 0.0
var lastElmShown: float = -10.0
var elmShownStart: float = -10.0
var iBS: float = 0.0
var nImp = {} # impurity atoms / m^3 in the plasma, per material
var neImp: float = 0.0 # electrons from impurities
var pRad: float = 0.0

# Primary Heat
var pThermal: float = 0.0

var ne: float = 0.0
var neScaled: float = 0.0
var vloop: float = 0.0
var pOhm: float = 0.0

# Tokamak
var lockout: bool = false
var disrupting: float = 0.0

func _init(Elevation, Temperature, RatedPressure, tf, ef, cs, vs, shader, Contents = {}):
	super(Elevation, Temperature, RatedPressure, MeasuredVolume, Contents)
	ratedPressure = RatedPressure
	TF = tf
	EF = ef
	CS = cs
	VS = vs
	MaterialOverride = shader
	plasmaMajor = _uniform("major_radius", 12.9)
	plasmaMinor = _uniform("minor_radius", 4.22) * _uniform("separatrix", 0.92)
	plasmaElong = _uniform("elongation", 1.55)
	bvFlatTop = MU0 * IP_FLATTOP / (4.0 * PI *plasmaMajor) * (log(8.0 * plasmaMajor / plasmaMinor) - 0.7)
	gapOut = MajorRadius + MinorRadius - (plasmaMajor + plasmaMinor)
	gapIn = (plasmaMajor - plasmaMinor) - (MajorRadius - MinorRadius)
	lastCS = cs.current

func _uniform(name, fallback):
	if MaterialOverride == null: # scene not up yet (or headless/client): fallbacks match plasma.gdshader
		return fallback
	var v = MaterialOverride.get_shader_parameter(name)
	return fallback if v == null else v

func _sigmaV(tKeV):
	var t = clamp(tKeV, 0.2, 100.0)
	var th = t / (1.0 - t * (1.51361e-2 + t * (4.60643e-3 + t * -1.0675e-4)) / (1.0 + t * (7.51886e-2 + t * (1.35e-2 + t * 1.366e-5))))
	var xi = pow(34.3827 * 34.3827 / (4.0 * th), 1.0 / 3.0)
	return 1.17302e-9 * th * sqrt(xi / (1124656.0 * t * t *t)) * exp(-3.0 * xi) * 1.0e-6

# Approximate coronal cooling rate, W m^3: line radiation peak + bremsstrahlung tail
func _lz(spec, tEV):
	var t = max(tEV, 1.0)
	return spec[2] * exp(-pow(log(t / spec[3]), 2.0) / (2.0 * spec[4] * spec[4])) + 5.35e-37 * spec[5] * spec[5] * sqrt(t / 1000.0)

# Break a material down (Air -> N2/O2/Ar, Water -> H2O/D2O -> O, ...) into impurity masses
func _addImpurity(m, mass, out):
	if IMPURITY.has(m):
		out[m] = out.get(m, 0.0) + mass
	elif Common.Info.has(m) and Common.Info[m].has("Composition"):
		var comp = Common.Info[m]["Composition"]
		for c in comp:
			if c != Common.Materials.D2:
				_addImpurity(c, mass * comp[c], out)

func step(dt):
	if dt <= 0.0:
		return
	var rMaj = plasmaMajor + plasmaShift
	var area = plasmaMinor * plasmaMinor * plasmaElong * PI # m^2
	var vol = 2.0 * PI * rMaj * area # m^3
	var bt = TF.getFieldT() * TF.majorRadius / rMaj
	vloop = CS_PLASMA_M * (CS.current - lastCS) / dt
	lastCS = CS.current
	
	var d2mol = contents.get(Common.Materials.D2, 0.0) / Common.MolarMass[Common.Materials.D2]
	var pTotal = getPressure()
	pressure = pTotal
	pressureMPa = pTotal * 1000.0
	var purity = 0.0
	if pTotal > 0.0:
		purity = d2mol * Common.R * temperature / volume / pTotal
	var neTarget = 2.0 * d2mol * AVOGADRO / vol
	if plasmaCurrent > 0.0:
		ne += (neTarget - ne) * (1.0 - exp(-dt / TAU_FUEL))
	else:
		ne = neTarget

	# Impurities: every other gas in the vessel enters the plasma the same way D2 does
	var impMass = {}
	for m in contents:
		if m != Common.Materials.D2:
			_addImpurity(m, contents[m], impMass)
	var neImpLast = neImp
	neImp = 0.0
	for m in IMPURITY:
		var spec = IMPURITY[m]
		var nTarget = impMass.get(m, 0.0) / Common.MolarMass[m] * spec[0] * AVOGADRO / vol
		var n = nImp.get(m, 0.0)
		if plasmaCurrent > 0.0:
			n += (nTarget - n) * (1.0 - exp(-dt / TAU_FUEL))
		else:
			n = nTarget
		nImp[m] = n
		neImp += n * spec[1]
	# Impurities arrive cold: the same plasma energy gets shared over more electrons
	if plasmaCurrent > 0.0 and neImp > neImpLast:
		plasmaTemp *= (ne + neImpLast) / (ne + neImp)
	neScaled = ne / 1.0e19
	pNBI = 0.0
	for beam in beams:
		var frac = beam.absorbedFraction(ne, 2.0 * plasmaMinor)
		pNBI += beam.power * frac
		add(Common.Materials.D2, beam.gasKgs * frac * dt)
	var iCD = NBCD_GAMMA * pNBI / max(ne / 1.0e20, 0.01) / rMaj
	var eps = plasmaMinor / rMaj
	var bp = MU0 * plasmaCurrent / (2.0 * PI * plasmaMinor * sqrt((1.0 + plasmaElong * plasmaElong) / 2.0))
	var fBS = 0.0
	if bp > 0.0:
		var betaP = 2.0 * MU0 * (2.0 * ne * plasmaTemp * EV) / (bp * bp)
		fBS = min(0.5, 0.5 * sqrt(eps) * betaP)
	iBS = fBS * plasmaCurrent
	iCD += iBS

	if vloop < BREAKDOWN_VLOOP:
		lockout = false
	if plasmaCurrent <= 0.0 and not lockout and vloop >= BREAKDOWN_VLOOP and bt >= BREAKDOWN_BT and pTotal <= BREAKDOWN_PRESSURE and purity >= BREAKDOWN_PURITY:
		plasmaCurrent = 1000.0
		plasmaTemp = 10.0

	# CS Ohmic heating
	if plasmaCurrent > 0.0 and disrupting == 0.0:
		var lp = MU0 * rMaj * (log(8.0 * rMaj / plasmaMinor) - 1.5)
		var eta = 5.2e-5 * 17.0 / pow(max(plasmaTemp, 5.0), 1.5)
		var rp = eta * 2.0 * PI * rMaj / area
		var ipInf = vloop / rp + iCD
		plasmaCurrent = ipInf + (plasmaCurrent - ipInf) * exp(-dt * rp / lp)
		if plasmaCurrent < 1000.0:
			plasmaCurrent = 0.0
			plasmaTemp = 0.0
		else:
			var neTot = ne + neImp
			var heatCap = max(3.0 * neTot * vol * EV, 1.0)
			pOhm = plasmaCurrent * plasmaCurrent * rp
			var tKeV = plasmaTemp / 1000.0
			var nFuel = ne / 2.0
			pFus = PROFILE_PEAK * nFuel * nFuel * _sigmaV(tKeV) * E_FUSION * vol
			pAlpha = ALPHA_FRAC * pFus
			var pBrem = 5.3e-37 * neTot * ne * sqrt(tKeV) * vol # off D ions; impurity brems is in _lz
			pRad = 0.0
			for m in IMPURITY:
				pRad += neTot * nImp[m] * _lz(IMPURITY[m], plasmaTemp) * vol
			var pHeat = max(pOhm + pNBI + pAlpha - pBrem, 1.0)
			plasmaH += (smoothstep(0.8 * P_LH, 1.2 * P_LH, pHeat) - plasmaH) * (1.0 - exp(-dt / 1.0))
			var pMW = max(pHeat / 1.0e6, 1.0)
			var tauScale = 0.0562 * pow(plasmaCurrent / 1.0e6, 0.93) * pow(bt, 0.15) * pow(pMW, -0.69) * pow(ne / 1.0e19, 0.41) * pow(2.5, 0.19) * pow(rMaj, 1.97) * pow(plasmaMinor / rMaj, 0.58) * pow(plasmaElong, 0.78)
			var tauE = tauScale * lerp(0.5, 1.0, plasmaH)
			var tEq = pHeat * tauE / heatCap # (p_ohm + p_nbi)  * tau_e / heatcap
			plasmaTemp += (clamp(tEq, 5.0, 20000.0) - plasmaTemp) * (1.0 - exp(-dt / tauE))
			plasmaTemp = max(plasmaTemp - pRad * dt / heatCap, 5.0) # impurity radiation drains energy directly
			var bvReq = MU0 * plasmaCurrent / (4.0 * PI * rMaj) * (log(8.0 * rMaj / plasmaMinor) - 0.7)
			var bv = EF.getFieldT() * EF_FIELD_SCALE
			var err = clamp((bvReq - bv) / bvFlatTop, -1.5, 1.5)
			plasmaShift += (err * plasmaMinor - plasmaShift) * (1.0 - exp(-dt / 0.5))
			plasmaQ95 = 5.0 * plasmaMinor * plasmaMinor * bt * (1.0 + plasmaElong * plasmaElong) / 2.0 / (rMaj * plasmaCurrent / 1.0e6)
			if plasmaQ95 < Q_MIN or plasmaShift > gapOut or plasmaShift < -gapIn or ne < NE_MIN:
				disrupting = 0.001
				print("DISRUPT q=", plasmaQ95, " shift=", plasmaShift, " gaps=", gapIn, " ", gapOut, " ne=", ne)
	elif disrupting > 0.0:
		disrupting += dt / DISRUPT_TIME
		plasmaCurrent *= exp(-dt / 0.1)
		if disrupting >= 1.0:
			plasmaCurrent = 0.0
			plasmaTemp = 0.0
			disrupting = 0.0
			lockout = true
	if plasmaCurrent <= 0.0:
		plasmaShift = 0.0
		plasmaQ95 = 15.0
		plasmaH = 0.0
		plasmaRot = 0.0
		elmClock = 0.0
		elmPulse = 0.0
		pFus = 0.0
		pAlpha = 0.0
		pOhm = 0.0
		pRad = 0.0
	if plasmaCurrent > 0.0:
		plasmaTime += dt
	elif plasmaTime > 0.0:
		lastPulse = plasmaTime
		plasmaTime = 0.0
	
	# Intrinsic rotation (Rice scaling, ~ stored energy / Ip) plus beam torque
	var wMJ = 3.0 * ne * plasmaTemp * EV * vol / 1.0e6
	var rotIntrinsic = ROT_INTRINSIC * wMJ / max(plasmaCurrent / 1.0e6, 1.0)
	var rotTarget = min(ROT_MAX, ROT_MAX * clamp(pNBI / ROT_REF_P, 0.0, 1.0) + rotIntrinsic)
	plasmaRot += (rotTarget - plasmaRot) * (1.0 - exp(-dt / TAU_ROT))
	
	var realNow = Time.get_ticks_msec() / 1000.0
	var realDt = clamp(realNow - lastReal, 0.0, 0.1)
	lastReal = realNow
	
	plasmaAngle = fmod(plasmaAngle + plasmaRot * dt, TAU)
	
	elmPulse = 0.0
	if plasmaH > 0.8:
		elmClock += dt
		if elmClock >= ELM_PERIOD:
			elmClock -= ELM_PERIOD
			contents[Common.Materials.D2] = contents.get(Common.Materials.D2, 0.0) * 0.97
			
			if realNow - lastElmShown >= 1.0:
				lastElmShown = realNow
				elmShownStart = realNow
		var shown = realNow - elmShownStart
		if shown >= 0.0 and shown < ELM_LEN:
			elmPulse = sin(PI * shown / ELM_LEN)
	else:
		elmClock = 0.0
	
	updateShader()
	
	var pNeutron = 0.8 * pFus
	pBlanket = BLANKET_M * pNeutron
	pExhaust = pOhm + pNBI + pAlpha
	pThermal = pBlanket + pExhaust

# Pushes the plasma state into the shader. Called from step() and, on multiplayer clients
# (which don't simulate), every frame from Plant using the replicated state.
func updateShader() -> void:
	var ipFrac = plasmaCurrent / IP_FLATTOP
	if MaterialOverride != null:
		MaterialOverride.set_shader_parameter("plasma_current", clamp(ipFrac, 0.0, 1.0))
		MaterialOverride.set_shader_parameter("startup", 1.0 - smoothstep(0.03, 0.3, ipFrac))
		MaterialOverride.set_shader_parameter("diverted", smoothstep(0.4, 0.8, ipFrac))
		MaterialOverride.set_shader_parameter("density", clamp(ne / NE_REF, 0.0, 1.0))
		MaterialOverride.set_shader_parameter("edge_temp", clamp(0.5 * plasmaTemp / TE_REF, 0.0, 1.0))
		MaterialOverride.set_shader_parameter("q95", clamp(plasmaQ95, 1.0, 15.0))
		MaterialOverride.set_shader_parameter("collapse", disrupting)
		MaterialOverride.set_shader_parameter("major_radius", plasmaMajor + plasmaShift)
		MaterialOverride.set_shader_parameter("h_mode", plasmaH)
		MaterialOverride.set_shader_parameter("elm", elmPulse)
		MaterialOverride.set_shader_parameter("turbulence", lerp(0.8, 0.25, plasmaH))
		MaterialOverride.set_shader_parameter("toroidal_speed", 0.0)
		MaterialOverride.set_shader_parameter("toroidal_angle", plasmaAngle)
