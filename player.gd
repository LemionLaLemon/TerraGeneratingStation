extends CharacterBody3D

@export var speed = 4.0
@export var jumpHeight = 2.5
@export var mouse_sens = 0.003
var gravity = 9.8
var isOnGround = false
@onready var cam = $Camera3D
@onready var cameraFOVNormal: float = cam.fov
@onready var Arm = get_parent().get_node("CanvasLayer/Control/Arm")
@onready var Dot = get_parent().get_node("CanvasLayer/Control/Dot")
var cameraFOVZoomed: float = 25.0
var zoomDefault: float = 25.0
var zoomMin: float = 3.0
var zoomSpeed: float = 180.0
var rmbLock = false
var hovered: CollisionObject3D = null
var hitPos = Vector3.ZERO
var hitNormal = Vector3.UP
var reach = 3.0
var armTween
var armTip = Vector2(1660, 800)
var armShoulder = Vector2(3800, 1500)
var armComp = Vector2.ZERO
var armScale = Vector2.ONE
var pokeTween
var target = cameraFOVNormal # FOV target

@onready var toggleZoom = Settings.get_setting("Controls", "ToggleZoom", false)
var zoomToggled: bool = false

func _ready():
	# Running scene.tscn directly (F6) = debug skip. Via the menu, the menu owns the mouse.
	if OS.is_debug_build() and not get_parent().has_meta("from_menu"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_viewport().physics_object_picking = false
	get_viewport().size_changed.connect(_fitArm)
	_fitArm()
	Settings.setting_changed.connect(func():
		toggleZoom = Settings.get_setting("Controls", "ToggleZoom", false)
		zoomToggled = false
	)

func _typing() -> bool: # a text box has the keyboard (chat), so keys are for it and not for walking around
	var f = get_viewport().gui_get_focus_owner()
	return (f is LineEdit and f.is_editing()) or f is TextEdit

func _overUI() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and get_viewport().gui_get_hovered_control() != null

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("Settings"):
		%SettingsMenu.close() if %SettingsMenu.menu_open else %SettingsMenu.open()
	
	if %SettingsMenu.menu_open:
		return
	
	if event.is_action_pressed("Documentation"):
		await %DocumentationMenu.close() if %DocumentationMenu.menu_open else %DocumentationMenu.open()
	
	if event.is_action_pressed("Release Cursor"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	
	if toggleZoom and event.is_action_pressed("Zoom"):
		zoomToggled = not zoomToggled
	
	if event.is_action_pressed("Zoom_In"):
		cameraFOVZoomed = max(cameraFOVZoomed * 0.85, zoomMin)
	if event.is_action_pressed("Zoom_Out"):
		cameraFOVZoomed = min(cameraFOVZoomed / 0.85, cameraFOVNormal)
	
	if event.is_action_pressed("Pin Document"):
		%DocumentationMenu.toggle_pin_document()

func _input(event):
	if %SettingsMenu.menu_open:
		return
	
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s = mouse_sens * cam.fov / cameraFOVNormal
		rotate_y(-event.relative.x * s)
		cam.rotate_x(-event.relative.y * s)
		cam.rotation.x = clamp(cam.rotation.x, deg_to_rad(-89), deg_to_rad(89))
	
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_RIGHT and hovered and not _overUI():
		hovered.input_event.emit(cam, event, hitPos, hitNormal, 0)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Arm.visible:
		_pokeArm()

func _process(dt):
	if %SettingsMenu.menu_open:
		return
	var captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not rmbLock
	var rmb = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var show = captured and rmb
	if show and not Arm.visible:
		_swingArm()
	Arm.visible = show
	Dot.visible = captured and not rmb
	
	var target: float = cameraFOVNormal
	var wantZoom = zoomToggled if toggleZoom else (Input.is_action_pressed("Zoom") and not _typing())
	if wantZoom:
		target = cameraFOVZoomed
	if not toggleZoom and not wantZoom:
		cameraFOVZoomed = zoomDefault # hold mode: back to default level on release

	cam.fov = lerp(cam.fov, target, 1.0 - exp(-10.0 * dt))
func Jump(): 
	if isOnGround:
		velocity.y += jumpHeight; #shouldn't this be multiplied by deltaTime?
	#jumps are instant, and so aren't multiplied by deltaTime
	#print("I've jumped!")

func _physics_process(dt):
	if %SettingsMenu.menu_open:
		return
	var dir = Vector3.ZERO
	if not _typing():
		if Input.is_physical_key_pressed(KEY_W): dir -= transform.basis.z
		if Input.is_physical_key_pressed(KEY_S): dir += transform.basis.z
		if Input.is_physical_key_pressed(KEY_A): dir -= transform.basis.x
		if Input.is_physical_key_pressed(KEY_D): dir += transform.basis.x
		if Input.is_physical_key_pressed(KEY_SPACE):
			Jump()
	dir = dir.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if not is_on_floor():
		isOnGround = false
		velocity.y -= gravity * dt
	else:
		isOnGround = true
	move_and_slide()
	
	var obj = null
	var pos = get_viewport().get_mouse_position()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		pos = get_viewport().get_visible_rect().size / 2
	var from = cam.project_ray_origin(pos)
	var q = PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(pos) * reach)
	q.exclude = [get_rid()]
	q.collision_mask = 1
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit and not _overUI():
		obj = hit.collider
		hitPos = hit.position
		hitNormal = hit.normal
	if obj != hovered:
		if hovered: 
			hovered.mouse_exited.emit()
		if obj: 
			obj.mouse_entered.emit()
		hovered = obj

func _fitArm():
	var v = get_viewport().get_visible_rect().size
	var s = max(v.y * 0.5 / 1104.0, v.x * .5 / 2436.0) * 1.02
	Arm.position -= armComp
	Arm.scale = Vector2(s, s)
	armScale = Arm.scale
	armComp = (armTip - armShoulder) * (1.0 - s)
	Arm.pivot_offset = armShoulder
	Arm.position += armComp

func _swingArm():
	if armTween:
		armTween.kill()
	Arm.rotation_degrees = -40.0
	armTween = create_tween()
	armTween.tween_property(Arm, "rotation_degrees", 0.0, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _pokeArm():
	if pokeTween:
		pokeTween.kill()
	Arm.scale = armScale
	pokeTween = create_tween()
	pokeTween.tween_property(Arm, "scale", armScale * 0.97, 0.04)
	pokeTween.tween_property(Arm, "scale", armScale * 1.05, 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	pokeTween.tween_property(Arm, "scale", armScale, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
