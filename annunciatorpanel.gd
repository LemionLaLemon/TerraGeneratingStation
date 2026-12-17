extends Node3D

var tiles = []
var testing = false
var horn = false
var ringback = false
var _panel: int = -1 # slot in AnnunciatorData.PANELS
@onready var alarm = $Alarm
@onready var ringbackAlarm = $Ringback
@export var controls: Node3D

func _ready():
	tiles = get_children().filter(func(c): return c.has_method("lit"))
	_panel = AnnunciatorBank.panel_index(self)
	if _panel < 0:
		push_error("Annunciator panel %s is not in annunciator_data.gd; run tools/gen_annunciators.gd" % get_path())
	controls.ack.connect(ack)
	controls.reset.connect(reset)
	controls.test.connect(test)
	alarm.volume_db = -80.0
	alarm.play(fmod(Time.get_ticks_msec(), 500.0) / 1000.0)
	ringbackAlarm.volume_db = -80.0
	ringbackAlarm.play(fmod(Time.get_ticks_msec(), 800.0) / 1000.0)

func _process(_dt):
	var ms = Time.get_ticks_msec()
	var fast = int(ms / 250) % 2 == 0
	var slow = int(ms / 500) % 2 == 0
	horn = false
	ringback = false
	for tile in tiles:
		var st: int = tile.state
		if st == tile.States.Alarm:
			horn = true
		if st == tile.States.Ringback:
			ringback = true
		tile.set_lit(tile.lit(fast, slow, testing))
	alarm.volume_db = 0.0 if horn else -80.0
	ringbackAlarm.volume_db = -12.5 if ringback else -80.0

# ACK / RESET act on the whole panel and are decided by the plant, so everyone sees them.
func ack():
	Plant.command("Annunciators", "annAck", [_panel])

func reset():
	Plant.command("Annunciators", "annReset", [_panel])

func test(on):
	testing = on
