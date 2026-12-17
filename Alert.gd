class_name Alert
extends CanvasLayer

static var instance: CanvasLayer

func _ready() -> void:
	instance = self

func _on_close_pressed() -> void:
	close()

static func alert(title: String, description: String) -> void:
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Title").text = title
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Description").text = description
	instance.get_node("Alert").visible = true

static func close():
	instance.get_node("Alert").visible = false
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Title").text = ""
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Description").text = ""
