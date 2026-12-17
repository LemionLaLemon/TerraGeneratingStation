class_name Alert
extends CanvasLayer

signal closed # the player dismissed the alert with its button

static var instance: Alert

func _ready() -> void:
	instance = self

func _on_close_pressed() -> void:
	close()
	closed.emit()

static func alert(title: String, description: String) -> void:
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Title").text = title
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Description").text = description
	instance.get_node("Alert").visible = true

static func is_open() -> bool:
	return instance != null and instance.get_node("Alert").visible

static func dismiss() -> void:
	# Same as pressing the CLOSE button (emits `closed`, which the host flow waits for).
	if is_open():
		close()
		instance.closed.emit()

static func close():
	instance.get_node("Alert").visible = false
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Title").text = ""
	instance.get_node("Alert/Panel/MarginContainer/VBoxContainer/Description").text = ""
