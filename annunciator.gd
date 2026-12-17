@tool
extends Node3D

enum States {
	Normal,
	Alarm,
	Acknowledged,
	Ringback
}

@export_multiline var label: String = "":
	set(value):
		label = value
		if is_node_ready():
			$Label.text = value
@export var condition: String = "" # also in annunciator_data.gd (regenerate after editing)
@export var ringback: bool = true
@export var litColor: Color = Color("#FFFFFF")
@export var unlitColor: Color = Color("808080")
@onready var tile = $Cube
var _idx: int = -1 # this tile's slot in Plant.Annunciators (see tools/gen_annunciators.gd)

# The alarm state machine lives in the plant (Plant/annunciators.gd) and is replicated, so every
# player sees the same thing. This node only shows it.
var state: int:
	get:
		if _idx < 0:
			return States.Normal
		var s: PackedInt32Array = Plant.Annunciators.states
		return s[_idx] if _idx < s.size() and s[_idx] >= 0 else States.Normal

func _ready():
	$Label.text = label
	if Engine.is_editor_hint():
		return
	_idx = AnnunciatorBank.tile_index(self)
	if _idx < 0:
		push_error("Annunciator %s is not in annunciator_data.gd; run tools/gen_annunciators.gd" % get_path())
	elif AnnunciatorData.TILES[_idx][2] != condition or AnnunciatorData.TILES[_idx][3] != ringback:
		push_error("Annunciator %s changed since annunciator_data.gd was generated; run tools/gen_annunciators.gd" % get_path())
	tile.set_surface_override_material(1, tile.get_active_material(1).duplicate())
	set_lit(false)

func lit(fast, slow, test) -> bool:
	var s := state
	return test or s == States.Acknowledged or (s == States.Alarm and fast) or (s == States.Ringback and slow)

func set_lit(on: bool):
	tile.get_surface_override_material(1).albedo_color = litColor if on else unlitColor
	tile.get_surface_override_material(1).emission = litColor
	tile.get_surface_override_material(1).emission_enabled = on
