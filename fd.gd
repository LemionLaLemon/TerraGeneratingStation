extends Node3D

@export var page: PackedScene
@export var updateEvery: float = 0.5 # seconds
var pageNode
var t: float = 0.0

func _ready():
	pageNode = page.instantiate()
	$SubViewport.add_child(pageNode)

func _process(dt):
	var dead = Plant.LossOfDigitalControls.isClosed()
	pageNode.visible = not dead
	t += dt
	if t >= updateEvery:
		t = 0.0
		if not dead:
			pageNode.refresh()
		$SubViewport.render_target_update_mode = SubViewport.UPDATE_ONCE
