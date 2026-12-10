extends Node
# TEMPORARY: logs the turbine and blanket state to a CSV while you operate, so the run-up can be
# analysed afterwards. Remove the TurbineTrace line from [autoload] in project.godot when done.
# File: ~/.local/share/godot/app_userdata/Terra Generating Station/turbine_trace.csv
# (a new session overwrites it). Only logs while the turbine is turning or has a speed target.

var _f: FileAccess
var _simt: float = 0.0
var _n: int = 0

func _ready() -> void:
	_f = FileAccess.open("user://turbine_trace.csv", FileAccess.WRITE)
	_f.store_line("wall_s,sim_s,dt_eff,acc32,acc64,rpm,ref,target,ctl_pos,stop_pos,pid_auto,pid_out,pid_sp,pid_pv,steam_MPa,flow_kgs,bpvA,opc,tripped,synced,mw,blanket_K,pBlanket_MW")

func _physics_process(dt: float) -> void:
	var P = get_node_or_null("/root/Plant")
	if P == null or _f == null:
		return
	var T = P.MainTurbine
	var a32 = P.Accel32x.isClosed()
	var a64 = P.Accel64x.isClosed()
	var d = dt * (32.0 if a32 else 1.0) * (64.0 if a64 else 1.0)
	_simt += d
	if T.rpm < 1.0 and T.speedTarget <= 0.0:
		return
	var C = P.TurbineController
	_f.store_line("%.2f,%.2f,%.4f,%d,%d,%.2f,%.2f,%.1f,%.4f,%.3f,%d,%.4f,%.3f,%.3f,%.4f,%.2f,%.3f,%d,%d,%d,%.2f,%.2f,%.2f" % [
		Time.get_ticks_msec() / 1000.0, _simt, d, 1 if a32 else 0, 1 if a64 else 0,
		T.rpm, T.speedRef, T.speedTarget, P.TurbineControlValve.position, P.TurbineStopValve.position,
		1 if C.auto else 0, C.out, C.setpoint, C.getActual(),
		P.MainSteam.getPressure() / 1.0e6, T.steamLink.flow_kgs, P.BPVA.position,
		1 if T.opc else 0, 1 if T.tripped else 0, 1 if T.synchronized else 0, T.getMw(),
		P.PrimaryHeatLoop.getTemperature(), P.TerraTokamak.pBlanket / 1.0e6])
	_n += 1
	if _n % 60 == 0:
		_f.flush()
