extends Control

@onready var SessionName: Label = %SessionName
@onready var SessionCapacity: Label = %SessionCapacity
@onready var SessionJoin: Button = %SessionJoin

func setup(sessionId: String, sessionName: String, players: int, capacity: int):
	SessionName.text = sessionName
	SessionCapacity.text = str(players) + "/" + str(capacity)
	SessionJoin.pressed.connect(func():
		Net.join(sessionId)
	)
	
