class_name AnnunciatorBank
extends RefCounted
# Server-side annunciator logic. One state per tile (see AnnunciatorData, generated from scene.tscn),
# evaluated against the plant on whoever simulates it, and replicated to clients like any other plant
# value. ACK / RESET are per panel and go through Plant.command(), so one operator's ACK silences the
# horn for everybody and a late joiner sees the real state.
#
# Tile states (same numbers as annunciator.gd's States enum):
#   0 Normal, 1 Alarm (flashing, horn), 2 Acknowledged (steady), 3 Ringback (slow flash, bell)
# -1 = not evaluated yet. An alarm already active at the first evaluation starts Acknowledged.

const NORMAL := 0
const ALARM := 1
const ACKNOWLEDGED := 2
const RINGBACK := 3
const EVAL_EVERY := 0.1 # plant seconds between evaluations (the plant may run 64x)

var states := PackedInt32Array() # replicated
var _exprs: Array = []
var _acc: float = 0.0

func _init() -> void:
	var n := AnnunciatorData.TILES.size()
	states.resize(n)
	states.fill(-1)
	for t in AnnunciatorData.TILES:
		var e := Expression.new()
		if e.parse(t[2]) != OK:
			push_error("Annunciator %s: bad condition '%s'" % [t[0], t[2]])
			e = null
		_exprs.append(e)

func step(dt: float) -> void:
	_acc += dt
	if _acc < EVAL_EVERY:
		return
	_acc = 0.0
	for i in states.size():
		var a := _active(i)
		match states[i]:
			-1:
				states[i] = ACKNOWLEDGED if a else NORMAL
			NORMAL:
				if a:
					states[i] = ALARM
			ACKNOWLEDGED:
				if not a:
					states[i] = RINGBACK if AnnunciatorData.TILES[i][3] else NORMAL
			RINGBACK:
				if a:
					states[i] = ALARM

func _active(i: int) -> bool:
	var e: Expression = _exprs[i]
	if e == null:
		return false
	var v = e.execute([], Plant)
	return not e.has_execute_failed() and bool(v)

# Commands (allow-listed in Plant.ALLOWED_CALL, so clients can send them).
func annAck(panel = -1) -> void:
	if typeof(panel) != TYPE_INT:
		return
	for i in states.size():
		if AnnunciatorData.TILES[i][1] == panel and states[i] == ALARM:
			states[i] = ACKNOWLEDGED

func annReset(panel = -1) -> void:
	if typeof(panel) != TYPE_INT:
		return
	for i in states.size():
		if AnnunciatorData.TILES[i][1] == panel and states[i] == RINGBACK:
			states[i] = NORMAL

# --- lookups used by the scene's tile / panel scripts ---

# Path of `node` relative to the root of the game scene (the scene may be added under the menu).
static func scene_path(node: Node) -> String:
	var top := node
	while top.get_parent() != null and top.get_parent() != node.get_tree().root:
		top = top.get_parent()
	return str(top.get_path_to(node))

static func tile_index(node: Node) -> int:
	var path := scene_path(node)
	for i in AnnunciatorData.TILES.size():
		if AnnunciatorData.TILES[i][0] == path:
			return i
	return -1

static func panel_index(node: Node) -> int:
	return AnnunciatorData.PANELS.find(scene_path(node))
