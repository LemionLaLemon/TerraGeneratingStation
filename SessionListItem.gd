extends Control

signal join_requested(code: String)

@onready var SessionName: Label = %SessionName
@onready var SessionCapacity: Label = %SessionCapacity
@onready var SessionJoin: Button = %SessionJoin

func setup(sessionId: String, sessionName: String, players: int, capacity: int) -> void:
	SessionName.text = sessionName
	SessionCapacity.text = "%d/%d" % [players, capacity]
	SessionJoin.disabled = players >= capacity
	SessionJoin.pressed.connect(func(): join_requested.emit(sessionId))
