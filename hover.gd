extends Node

const highlight = preload("res://hover.tres")
var tooltip: Control

var hovered = null
var meshes = {}

func _ready() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	tooltip = preload("res://tooltip.tscn").instantiate()
	layer.add_child(tooltip)
	tooltip.hide()

# Built lazily: the game scene is loaded after this autoload (menu -> game), and later
# equipment may be spawned at runtime.
func _meshesOf(node) -> Array:
	if not meshes.has(node):
		var list = node.find_children("*", "MeshInstance3D", true, false)
		if node is MeshInstance3D:
			list.append(node)
		meshes[node] = list
	return meshes[node]

func _overUI() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and get_viewport().gui_get_hovered_control() != null

func pick():
	var camera = get_viewport().get_camera_3d()
	if camera == null:
		return null
	var mouse = get_viewport().get_mouse_position()
	var from = camera.project_ray_origin(mouse)
	var to = from + camera.project_ray_normal(mouse) * 5.0 # meters
	var query = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1 | (1 << 19)
	var hit = camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var node = hit.collider
	while node and not node.is_in_group("interactable"):
		node = node.get_parent()
	return node

func set_highlight(node, state):
	if node == null:
		return
	for mesh in _meshesOf(node):
		mesh.material_overlay = highlight if state and Settings.get_setting("Controls", "Highlight") else null

func update_tooltip():
	var equipment = tooltip.get_node("VBoxContainer/Equipment")
	var description = tooltip.get_node("VBoxContainer/Description")
	if hovered == null or not Settings.get_setting("Controls", "Tooltip"):
		tooltip.hide()
		return
	equipment.visible = not hovered.equipmentTag == ""
	description.visible = not hovered.description == ""
	equipment.text = hovered.equipmentTag
	description.text = hovered.description
	tooltip.show()

func _physics_process(_delta: float) -> void:
	var scene = get_tree().current_scene
	var settings_menu = scene.get_node_or_null("%SettingsMenu") if scene else null
	if settings_menu and settings_menu.menu_open:
		return
	if _overUI():
		return
	var target = pick()
	if target != hovered:
		set_highlight(hovered, false)
		hovered = target
		set_highlight(hovered, true)
		update_tooltip()
	if tooltip.visible:
		tooltip.position = get_viewport().get_mouse_position() + Vector2(8, -8)
